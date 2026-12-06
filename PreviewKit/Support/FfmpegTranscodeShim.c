// 用 libavcodec 做「解码 -> H.264 + AAC -> MP4 分片」的转码。
// 用于容器能封装但 AVFoundation 解不了的编码（VP9 / AV1 / Xvid 等）。
// 每段只转 duration 秒，输出独立的 MP4，播放器可以转一段播一段。
// 优先用 VideoToolbox 硬件编码，失败则回落到 libx264。

#include "FfmpegTranscodeShim.h"

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/channel_layout.h>
#include <libavutil/error.h>
#include <libavutil/imgutils.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>
#include <stdlib.h>
#include <string.h>

static void lk_set_error(char **out, int err, const char *fallback) {
    if (!out) {
        return;
    }
    char buffer[AV_ERROR_MAX_STRING_SIZE] = {0};
    if (err < 0 && av_strerror(err, buffer, sizeof(buffer)) == 0) {
        *out = strdup(buffer);
    } else {
        *out = strdup(fallback ? fallback : "未知错误");
    }
}

static void lk_set_message(char **out, const char *message) {
    if (out) {
        *out = strdup(message);
    }
}

typedef struct {
    AVFormatContext *in;
    AVFormatContext *out;
    AVCodecContext *video_dec;
    AVCodecContext *video_enc;
    AVCodecContext *audio_dec;
    AVCodecContext *audio_enc;
    struct SwsContext *sws;
    struct SwrContext *swr;
    AVFrame *decoded;
    AVFrame *converted;
    AVFrame *audio_frame;
    AVAudioFifo *audio_fifo;
    AVPacket *packet;
    int video_index;
    int audio_index;
    int video_out_index;
    int audio_out_index;
    int64_t video_frames;
    int64_t audio_samples;
    double start_seconds;
    double end_seconds;
    int stopped;
    lk_progress_callback progress;
    void *progress_opaque;
    double last_progress_seconds;
} lk_transcode;

// 转码过程中按已处理的源时间回报进度，节流到 0.25 秒一次。
static void lk_report_progress(lk_transcode *c, double seconds) {
    if (!c->progress || seconds < c->last_progress_seconds + 0.25) {
        return;
    }
    c->last_progress_seconds = seconds;
    c->progress(seconds, c->progress_opaque);
}

// 把编码器当前可取的包写进输出文件。
static int lk_receive_packets(lk_transcode *c, AVCodecContext *encoder,
                              AVStream *target, char **error_out) {
    int ret;
    while ((ret = avcodec_receive_packet(encoder, c->packet)) == 0) {
        av_packet_rescale_ts(c->packet, encoder->time_base, target->time_base);
        c->packet->stream_index = target->index;
        ret = av_interleaved_write_frame(c->out, c->packet);
        av_packet_unref(c->packet);
        if (ret < 0) {
            lk_set_error(error_out, ret, "写入转码结果失败");
            return -1;
        }
    }
    if (ret != AVERROR(EAGAIN) && ret != AVERROR_EOF) {
        lk_set_error(error_out, ret, "读取编码结果失败");
        return -1;
    }
    return 0;
}

static int lk_open_decoder(AVFormatContext *in, int index,
                           AVCodecContext **out, char **error_out) {
    AVStream *stream = in->streams[index];
    const AVCodec *codec = avcodec_find_decoder(stream->codecpar->codec_id);
    if (!codec) {
        lk_set_message(error_out, "系统 ffmpeg 不支持这个编码");
        return -1;
    }
    AVCodecContext *context = avcodec_alloc_context3(codec);
    if (!context) {
        lk_set_message(error_out, "内存不足");
        return -1;
    }
    int ret = avcodec_parameters_to_context(context, stream->codecpar);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法读取编码参数");
        avcodec_free_context(&context);
        return -1;
    }
    context->pkt_timebase = stream->time_base;
    ret = avcodec_open2(context, codec, NULL);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法打开解码器");
        avcodec_free_context(&context);
        return -1;
    }
    *out = context;
    return 0;
}

static int lk_setup_video(lk_transcode *c, char **error_out) {
    AVStream *source = c->in->streams[c->video_index];

    const AVCodec *decoder = avcodec_find_decoder(source->codecpar->codec_id);
    if (!decoder) {
        lk_set_message(error_out, "系统 ffmpeg 不支持这个视频编码");
        return -1;
    }
    c->video_dec = avcodec_alloc_context3(decoder);
    if (!c->video_dec) {
        lk_set_message(error_out, "内存不足");
        return -1;
    }
    if (avcodec_parameters_to_context(c->video_dec, source->codecpar) < 0 ||
        avcodec_open2(c->video_dec, decoder, NULL) < 0) {
        lk_set_message(error_out, "无法打开视频解码器");
        return -1;
    }
    c->video_dec->pkt_timebase = source->time_base;

    const AVCodec *encoder = avcodec_find_encoder_by_name("h264_videotoolbox");
    if (!encoder) {
        encoder = avcodec_find_encoder(AV_CODEC_ID_H264);
    }
    if (!encoder) {
        lk_set_message(error_out, "内置 ffmpeg 缺少 H.264 编码器");
        return -1;
    }

    AVCodecContext *video_enc = avcodec_alloc_context3(encoder);
    if (!video_enc) {
        lk_set_message(error_out, "内存不足");
        return -1;
    }

    // H.264 要求宽高为偶数。
    video_enc->width = source->codecpar->width & ~1;
    video_enc->height = source->codecpar->height & ~1;
    if (video_enc->width <= 0 || video_enc->height <= 0) {
        lk_set_message(error_out, "视频尺寸无效");
        avcodec_free_context(&video_enc);
        return -1;
    }
    video_enc->pix_fmt = AV_PIX_FMT_YUV420P;

    AVRational frame_rate = av_guess_frame_rate(c->in, source, NULL);
    if (frame_rate.num <= 0 || frame_rate.den <= 0 || frame_rate.num > 240) {
        frame_rate = (AVRational){25, 1};
    }
    video_enc->framerate = frame_rate;
    video_enc->time_base = av_inv_q(frame_rate);
    // 每 2 秒一个关键帧，和 HLS 分片时长对齐，切分片时才不用等太久。
    int gop = (int)(2 * frame_rate.num / frame_rate.den);
    video_enc->gop_size = gop > 0 ? gop : 50;
    video_enc->max_b_frames = 0;
    video_enc->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;

    long long pixels = (long long)video_enc->width * video_enc->height;
    if (strcmp(encoder->name, "h264_videotoolbox") == 0) {
        video_enc->bit_rate = pixels > 1920LL * 1080 ? 8000000
                            : (pixels > 1280LL * 720 ? 5000000 : 2500000);
        video_enc->rc_max_rate = video_enc->bit_rate;
        video_enc->rc_buffer_size = (int)(video_enc->bit_rate / 2);
        av_opt_set(video_enc->priv_data, "allow_sw", "1", 0);
    } else {
        av_opt_set(video_enc->priv_data, "preset", "veryfast", 0);
        av_opt_set(video_enc->priv_data, "crf", "23", 0);
    }

    int ret = avcodec_open2(video_enc, encoder, NULL);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法打开视频编码器");
        avcodec_free_context(&video_enc);
        return -1;
    }
    c->video_enc = video_enc;

    AVStream *target = avformat_new_stream(c->out, NULL);
    if (!target) {
        lk_set_message(error_out, "无法创建视频轨道");
        return -1;
    }
    avcodec_parameters_from_context(target->codecpar, video_enc);
    target->time_base = video_enc->time_base;
    c->video_out_index = target->index;
    return 0;
}

static int lk_setup_audio(lk_transcode *c, char **error_out) {
    AVStream *source = c->in->streams[c->audio_index];

    const AVCodec *decoder = avcodec_find_decoder(source->codecpar->codec_id);
    if (!decoder) {
        return 1;  // 音频解不了就静音，不影响视频预览。
    }
    c->audio_dec = avcodec_alloc_context3(decoder);
    if (!c->audio_dec) {
        return 1;
    }
    if (avcodec_parameters_to_context(c->audio_dec, source->codecpar) < 0 ||
        avcodec_open2(c->audio_dec, decoder, NULL) < 0) {
        avcodec_free_context(&c->audio_dec);
        return 1;
    }
    c->audio_dec->pkt_timebase = source->time_base;

    const AVCodec *encoder = avcodec_find_encoder(AV_CODEC_ID_AAC);
    if (!encoder) {
        avcodec_free_context(&c->audio_dec);
        return 1;
    }
    AVCodecContext *audio_enc = avcodec_alloc_context3(encoder);
    if (!audio_enc) {
        avcodec_free_context(&c->audio_dec);
        return 1;
    }
    audio_enc->sample_fmt = AV_SAMPLE_FMT_FLTP;
    audio_enc->sample_rate = 48000;
    av_channel_layout_default(&audio_enc->ch_layout, 2);
    audio_enc->bit_rate = 128000;
    audio_enc->time_base = (AVRational){1, audio_enc->sample_rate};
    audio_enc->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;

    if (avcodec_open2(audio_enc, encoder, NULL) < 0) {
        avcodec_free_context(&audio_enc);
        avcodec_free_context(&c->audio_dec);
        return 1;
    }
    c->audio_enc = audio_enc;

    // AAC 编码器要求除最后一帧外，每帧恰好 frame_size 个采样；用 fifo 攒够再编码。
    c->audio_fifo = av_audio_fifo_alloc(audio_enc->sample_fmt,
                                        audio_enc->ch_layout.nb_channels, 8192);
    if (!c->audio_fifo) {
        lk_set_message(error_out, "内存不足");
        return -1;
    }

    AVStream *target = avformat_new_stream(c->out, NULL);
    if (!target) {
        lk_set_message(error_out, "无法创建音频轨道");
        return -1;
    }
    avcodec_parameters_from_context(target->codecpar, audio_enc);
    target->time_base = audio_enc->time_base;
    c->audio_out_index = target->index;
    return 0;
}

static int lk_process_video_frame(lk_transcode *c, AVFrame *frame,
                                  char **error_out) {
    AVCodecContext *encoder = c->video_enc;

    double seconds = 0;
    if (frame->pts != AV_NOPTS_VALUE) {
        seconds = frame->pts * av_q2d(c->video_dec->pkt_timebase);
    } else {
        seconds = c->start_seconds + (double)c->video_frames * av_q2d(encoder->time_base);
    }
    // 分段转码：跳过起点之前的帧，到终点就停。
    if (seconds + 0.010 < c->start_seconds) {
        return 0;
    }
    if (c->end_seconds > 0 && seconds >= c->end_seconds) {
        c->stopped = 1;
        return 0;
    }
    if (seconds > 0) {
        lk_report_progress(c, seconds);
    }

    if (!c->sws) {
        c->sws = sws_getContext(frame->width, frame->height, frame->format,
                                encoder->width, encoder->height, encoder->pix_fmt,
                                SWS_BILINEAR, NULL, NULL, NULL);
        if (!c->sws) {
            lk_set_message(error_out, "无法初始化画面缩放");
            return -1;
        }
    }
    if (!c->converted) {
        c->converted = av_frame_alloc();
        if (!c->converted) {
            lk_set_message(error_out, "内存不足");
            return -1;
        }
        c->converted->format = encoder->pix_fmt;
        c->converted->width = encoder->width;
        c->converted->height = encoder->height;
        int ret = av_frame_get_buffer(c->converted, 0);
        if (ret < 0) {
            lk_set_error(error_out, ret, "内存不足");
            return -1;
        }
    }
    int ret = av_frame_make_writable(c->converted);
    if (ret < 0) {
        lk_set_error(error_out, ret, "内存不足");
        return -1;
    }

    sws_scale(c->sws, (const uint8_t *const *)frame->data, frame->linesize, 0,
              frame->height, c->converted->data, c->converted->linesize);

    c->converted->pts = c->video_frames++;
    c->converted->duration = 1;

    ret = avcodec_send_frame(encoder, c->converted);
    if (ret < 0) {
        lk_set_error(error_out, ret, "视频编码失败");
        return -1;
    }
    return lk_receive_packets(c, encoder, c->out->streams[c->video_out_index], error_out);
}

// 确保音频输出帧已分配（容量为编码器要求的 frame_size）。
static int lk_ensure_audio_frame(lk_transcode *c, char **error_out) {
    if (c->audio_frame) {
        return 0;
    }
    AVCodecContext *encoder = c->audio_enc;
    c->audio_frame = av_frame_alloc();
    if (!c->audio_frame) {
        lk_set_message(error_out, "内存不足");
        return -1;
    }
    c->audio_frame->nb_samples = encoder->frame_size > 0 ? encoder->frame_size : 1024;
    c->audio_frame->format = encoder->sample_fmt;
    c->audio_frame->sample_rate = encoder->sample_rate;
    av_channel_layout_copy(&c->audio_frame->ch_layout, &encoder->ch_layout);
    int ret = av_frame_get_buffer(c->audio_frame, 0);
    if (ret < 0) {
        lk_set_error(error_out, ret, "内存不足");
        return -1;
    }
    return 0;
}

static int lk_send_audio_frame(lk_transcode *c, int samples, char **error_out) {
    int ret = av_frame_make_writable(c->audio_frame);
    if (ret < 0) {
        lk_set_error(error_out, ret, "内存不足");
        return -1;
    }
    av_audio_fifo_read(c->audio_fifo, (void **)c->audio_frame->data, samples);
    c->audio_frame->nb_samples = samples;
    c->audio_frame->pts = c->audio_samples;
    c->audio_samples += samples;
    ret = avcodec_send_frame(c->audio_enc, c->audio_frame);
    if (ret < 0) {
        lk_set_error(error_out, ret, "音频编码失败");
        return -1;
    }
    return lk_receive_packets(c, c->audio_enc,
                              c->out->streams[c->audio_out_index], error_out);
}

// 把 fifo 里的完整帧全部编码；flush_last 时把不足一帧的尾巴作为最后一帧送出。
static int lk_drain_audio_fifo(lk_transcode *c, int flush_last, char **error_out) {
    if (!c->audio_enc || !c->audio_fifo) {
        return 0;
    }
    if (lk_ensure_audio_frame(c, error_out) < 0) {
        return -1;
    }
    int frame_size = c->audio_enc->frame_size > 0 ? c->audio_enc->frame_size : 1024;
    for (;;) {
        int available = av_audio_fifo_size(c->audio_fifo);
        if (available >= frame_size) {
            if (lk_send_audio_frame(c, frame_size, error_out) < 0) {
                return -1;
            }
        } else if (flush_last && available > 0) {
            return lk_send_audio_frame(c, available, error_out);
        } else {
            return 0;
        }
    }
}

static int lk_process_audio_frame(lk_transcode *c, AVFrame *frame,
                                  char **error_out) {
    AVCodecContext *encoder = c->audio_enc;
    if (!encoder) {
        return 0;
    }

    if (frame->pts != AV_NOPTS_VALUE) {
        double seconds = frame->pts * av_q2d(c->audio_dec->pkt_timebase);
        if (seconds + 0.020 < c->start_seconds) {
            return 0;
        }
        if (c->end_seconds > 0 && seconds > c->end_seconds + 0.050) {
            return 0;
        }
    }

    if (!c->swr) {
        AVChannelLayout input_layout = frame->ch_layout;
        if (input_layout.nb_channels <= 0) {
            av_channel_layout_default(&input_layout, 2);
        }
        int ret = swr_alloc_set_opts2(&c->swr, &encoder->ch_layout,
                                      encoder->sample_fmt, encoder->sample_rate,
                                      &input_layout, frame->format,
                                      frame->sample_rate, 0, NULL);
        if (ret < 0 || !c->swr || swr_init(c->swr) < 0) {
            lk_set_message(error_out, "无法初始化音频重采样");
            return -1;
        }
    }

    int channels = encoder->ch_layout.nb_channels;
    int max_out = (int)av_rescale_rnd(
        swr_get_delay(c->swr, frame->sample_rate) + frame->nb_samples,
        encoder->sample_rate, frame->sample_rate, AV_ROUND_UP);
    if (max_out <= 0) {
        return 0;
    }

    uint8_t **out = NULL;
    int linesize = 0;
    int ret = av_samples_alloc_array_and_samples(&out, &linesize, channels,
                                                 max_out, encoder->sample_fmt, 0);
    if (ret < 0) {
        lk_set_error(error_out, ret, "内存不足");
        return -1;
    }

    int got = swr_convert(c->swr, out, max_out,
                          (const uint8_t **)frame->extended_data, frame->nb_samples);
    if (got < 0) {
        av_freep(&out[0]);
        av_freep(&out);
        lk_set_error(error_out, got, "音频重采样失败");
        return -1;
    }
    if (got > 0 && av_audio_fifo_write(c->audio_fifo, (void **)out, got) < 0) {
        av_freep(&out[0]);
        av_freep(&out);
        lk_set_message(error_out, "内存不足");
        return -1;
    }
    av_freep(&out[0]);
    av_freep(&out);

    return lk_drain_audio_fifo(c, 0, error_out);
}

// 把重采样器里剩余的音频取出来写入 fifo，再编码。
static int lk_flush_audio_resampler(lk_transcode *c, char **error_out) {
    if (!c->audio_enc || !c->swr || !c->audio_fifo) {
        return 0;
    }
    int frame_size = c->audio_enc->frame_size > 0 ? c->audio_enc->frame_size : 1024;
    int channels = c->audio_enc->ch_layout.nb_channels;
    for (;;) {
        uint8_t **out = NULL;
        int linesize = 0;
        int ret = av_samples_alloc_array_and_samples(&out, &linesize, channels,
                                                     frame_size,
                                                     c->audio_enc->sample_fmt, 0);
        if (ret < 0) {
            lk_set_error(error_out, ret, "内存不足");
            return -1;
        }
        int got = swr_convert(c->swr, out, frame_size, NULL, 0);
        if (got < 0) {
            av_freep(&out[0]);
            av_freep(&out);
            lk_set_error(error_out, got, "音频重采样失败");
            return -1;
        }
        if (got > 0 && av_audio_fifo_write(c->audio_fifo, (void **)out, got) < 0) {
            av_freep(&out[0]);
            av_freep(&out);
            lk_set_message(error_out, "内存不足");
            return -1;
        }
        av_freep(&out[0]);
        av_freep(&out);
        if (got <= 0) {
            break;
        }
    }
    return lk_drain_audio_fifo(c, 1, error_out);
}

static int lk_flush_decoders(lk_transcode *c, char **error_out) {
    int ret;

    if (c->video_dec) {
        ret = avcodec_send_packet(c->video_dec, NULL);
        if (ret < 0 && ret != AVERROR_EOF) {
            lk_set_error(error_out, ret, "无法结束视频解码");
            return -1;
        }
        while (avcodec_receive_frame(c->video_dec, c->decoded) == 0) {
            if (!c->stopped) {
                if (lk_process_video_frame(c, c->decoded, error_out) < 0) {
                    av_frame_unref(c->decoded);
                    return -1;
                }
            }
            av_frame_unref(c->decoded);
        }
    }

    if (c->audio_dec) {
        ret = avcodec_send_packet(c->audio_dec, NULL);
        if (ret < 0 && ret != AVERROR_EOF) {
            avcodec_free_context(&c->audio_dec);
            return 0;
        }
        while (avcodec_receive_frame(c->audio_dec, c->decoded) == 0) {
            if (!c->stopped && lk_process_audio_frame(c, c->decoded, error_out) < 0) {
                av_frame_unref(c->decoded);
                return -1;
            }
            av_frame_unref(c->decoded);
        }
    }

    if (lk_flush_audio_resampler(c, error_out) < 0) {
        return -1;
    }

    if (c->video_enc) {
        ret = avcodec_send_frame(c->video_enc, NULL);
        if (ret < 0 && ret != AVERROR_EOF) {
            lk_set_error(error_out, ret, "无法结束视频编码");
            return -1;
        }
        ret = lk_receive_packets(c, c->video_enc,
                                 c->out->streams[c->video_out_index], error_out);
        if (ret < 0) {
            return ret;
        }
    }
    if (c->audio_enc) {
        ret = avcodec_send_frame(c->audio_enc, NULL);
        if (ret < 0 && ret != AVERROR_EOF) {
            lk_set_error(error_out, ret, "无法结束音频编码");
            return -1;
        }
        ret = lk_receive_packets(c, c->audio_enc,
                                 c->out->streams[c->audio_out_index], error_out);
        if (ret < 0) {
            return ret;
        }
    }
    return 0;
}

static void lk_transcode_free(lk_transcode *c) {
    if (c->packet) {
        av_packet_free(&c->packet);
    }
    if (c->sws) {
        sws_freeContext(c->sws);
    }
    if (c->swr) {
        swr_free(&c->swr);
    }
    av_frame_free(&c->decoded);
    av_frame_free(&c->converted);
    av_frame_free(&c->audio_frame);
    av_audio_fifo_free(c->audio_fifo);
    c->audio_fifo = NULL;
    avcodec_free_context(&c->video_dec);
    avcodec_free_context(&c->video_enc);
    avcodec_free_context(&c->audio_dec);
    avcodec_free_context(&c->audio_enc);
    if (c->out) {
        if (c->out->pb && !(c->out->oformat->flags & AVFMT_NOFILE)) {
            avio_closep(&c->out->pb);
        }
        avformat_free_context(c->out);
    }
    if (c->in) {
        avformat_close_input(&c->in);
    }
}

int lk_transcode_segment_to_mp4(const char *input, const char *output,
                                double start_seconds, double duration_seconds,
                                lk_progress_callback progress, void *progress_opaque,
                                char **error_out) {
    if (error_out) {
        *error_out = NULL;
    }

    lk_transcode c;
    memset(&c, 0, sizeof(c));
    c.video_index = -1;
    c.audio_index = -1;
    c.start_seconds = start_seconds > 0 ? start_seconds : 0;
    c.end_seconds = duration_seconds > 0 ? c.start_seconds + duration_seconds : 0;
    c.progress = progress;
    c.progress_opaque = progress_opaque;
    int result = -1;
    int ret;

    ret = avformat_open_input(&c.in, input, NULL, NULL);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法打开视频文件");
        goto cleanup;
    }
    ret = avformat_find_stream_info(c.in, NULL);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法读取视频信息");
        goto cleanup;
    }

    // 跳到目标时间附近的关键帧，后面的帧按时间过滤。
    if (c.start_seconds > 0.001) {
        int64_t target = (int64_t)(c.start_seconds * AV_TIME_BASE);
        avformat_seek_file(c.in, -1, INT64_MIN, target, INT64_MAX, 0);
    }

    for (unsigned i = 0; i < c.in->nb_streams; i++) {
        enum AVMediaType type = c.in->streams[i]->codecpar->codec_type;
        if (type == AVMEDIA_TYPE_VIDEO && c.video_index < 0) {
            c.video_index = (int)i;
        } else if (type == AVMEDIA_TYPE_AUDIO && c.audio_index < 0) {
            c.audio_index = (int)i;
        }
    }
    if (c.video_index < 0) {
        lk_set_message(error_out, "文件里没有视频轨道");
        goto cleanup;
    }

    ret = avformat_alloc_output_context2(&c.out, NULL, "mp4", output);
    if (ret < 0 || !c.out) {
        lk_set_message(error_out, "无法创建 MP4 输出");
        goto cleanup;
    }

    if (lk_setup_video(&c, error_out) < 0) {
        goto cleanup;
    }
    if (c.audio_index >= 0 && lk_setup_audio(&c, error_out) < 0) {
        goto cleanup;
    }

    if (!(c.out->oformat->flags & AVFMT_NOFILE)) {
        ret = avio_open(&c.out->pb, output, AVIO_FLAG_WRITE);
        if (ret < 0) {
            lk_set_error(error_out, ret, "无法写入临时文件");
            goto cleanup;
        }
    }

    AVDictionary *options = NULL;
    av_dict_set(&options, "movflags", "+faststart", 0);
    ret = avformat_write_header(c.out, &options);
    av_dict_free(&options);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法写入 MP4 头");
        goto cleanup;
    }

    c.decoded = av_frame_alloc();
    c.packet = av_packet_alloc();
    if (!c.decoded || !c.packet) {
        lk_set_message(error_out, "内存不足");
        goto cleanup;
    }

    while (!c.stopped && av_read_frame(c.in, c.packet) >= 0) {
        int index = c.packet->stream_index;
        if (index == c.video_index) {
            ret = avcodec_send_packet(c.video_dec, c.packet);
            av_packet_unref(c.packet);
            if (ret < 0) {
                continue;  // 个别坏包不影响整体预览。
            }
            while (avcodec_receive_frame(c.video_dec, c.decoded) == 0) {
                if (lk_process_video_frame(&c, c.decoded, error_out) < 0) {
                    av_frame_unref(c.decoded);
                    goto cleanup;
                }
                av_frame_unref(c.decoded);
                if (c.stopped) {
                    break;
                }
            }
        } else if (index == c.audio_index && c.audio_dec) {
            ret = avcodec_send_packet(c.audio_dec, c.packet);
            av_packet_unref(c.packet);
            if (ret < 0) {
                continue;
            }
            while (avcodec_receive_frame(c.audio_dec, c.decoded) == 0) {
                if (lk_process_audio_frame(&c, c.decoded, error_out) < 0) {
                    av_frame_unref(c.decoded);
                    goto cleanup;
                }
                av_frame_unref(c.decoded);
            }
        } else {
            av_packet_unref(c.packet);
        }
    }

    if (lk_flush_decoders(&c, error_out) < 0) {
        goto cleanup;
    }

    ret = av_write_trailer(c.out);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法结束 MP4 文件");
        goto cleanup;
    }
    result = 0;

cleanup:
    lk_transcode_free(&c);
    return result;
}

void lk_transcode_free_error(char *error) {
    free(error);
}

double lk_probe_duration_seconds(const char *path) {
    if (!path) {
        return 0;
    }
    AVFormatContext *in = NULL;
    if (avformat_open_input(&in, path, NULL, NULL) < 0) {
        return 0;
    }
    double seconds = 0;
    if (avformat_find_stream_info(in, NULL) >= 0 && in->duration > 0) {
        seconds = (double)in->duration / AV_TIME_BASE;
    } else {
        // 容器没写总时长时，取各流里最大的 duration。
        for (unsigned i = 0; i < in->nb_streams; i++) {
            AVStream *stream = in->streams[i];
            if (stream->duration > 0 && stream->time_base.den > 0) {
                double s = (double)stream->duration * av_q2d(stream->time_base);
                if (s > seconds) {
                    seconds = s;
                }
            }
        }
    }
    avformat_close_input(&in);
    return seconds > 0 ? seconds : 0;
}

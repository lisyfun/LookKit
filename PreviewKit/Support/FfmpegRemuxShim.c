// 用 libavformat 做无重编码的容器转换：MKV/AVI/FLV/WMV/TS 等 -> MP4。
// 依赖 Homebrew 的 ffmpeg 头文件与动态库，构建时链接，安装时把动态库打进框架。

#include "FfmpegRemuxShim.h"

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/error.h>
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

int lk_remux_to_mp4(const char *input, const char *output,
                    double max_seconds, char **error_out) {
    if (error_out) {
        *error_out = NULL;
    }

    AVFormatContext *in = NULL;
    AVFormatContext *out = NULL;
    AVDictionary *options = NULL;
    AVPacket *packet = NULL;
    int *stream_map = NULL;
    int result = -1;

    int ret = avformat_open_input(&in, input, NULL, NULL);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法打开视频文件");
        goto cleanup;
    }

    ret = avformat_find_stream_info(in, NULL);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法读取视频信息");
        goto cleanup;
    }

    int has_video = 0;
    for (unsigned i = 0; i < in->nb_streams; i++) {
        enum AVMediaType type = in->streams[i]->codecpar->codec_type;
        if (type == AVMEDIA_TYPE_VIDEO) {
            has_video = 1;
            break;
        }
    }
    if (!has_video) {
        lk_set_message(error_out, "文件里没有视频轨道");
        goto cleanup;
    }

    ret = avformat_alloc_output_context2(&out, NULL, "mp4", output);
    if (ret < 0 || !out) {
        lk_set_message(error_out, "无法创建 MP4 输出");
        goto cleanup;
    }

    stream_map = malloc(sizeof(int) * in->nb_streams);
    if (!stream_map) {
        lk_set_message(error_out, "内存不足");
        goto cleanup;
    }
    for (unsigned i = 0; i < in->nb_streams; i++) {
        stream_map[i] = -1;
    }

    for (unsigned i = 0; i < in->nb_streams; i++) {
        AVStream *source = in->streams[i];
        enum AVMediaType type = source->codecpar->codec_type;
        if (type != AVMEDIA_TYPE_VIDEO && type != AVMEDIA_TYPE_AUDIO) {
            continue;
        }

        AVStream *target = avformat_new_stream(out, NULL);
        if (!target) {
            lk_set_message(error_out, "无法创建输出轨道");
            goto cleanup;
        }

        ret = avcodec_parameters_copy(target->codecpar, source->codecpar);
        if (ret < 0) {
            lk_set_error(error_out, ret, "无法复制轨道参数");
            goto cleanup;
        }
        target->codecpar->codec_tag = 0;
        stream_map[i] = target->index;
    }

    if (!(out->oformat->flags & AVFMT_NOFILE)) {
        ret = avio_open(&out->pb, output, AVIO_FLAG_WRITE);
        if (ret < 0) {
            lk_set_error(error_out, ret, "无法写入临时文件");
            goto cleanup;
        }
    }

    av_dict_set(&options, "movflags", "+faststart", 0);
    ret = avformat_write_header(out, &options);
    if (ret < 0) {
        lk_set_error(error_out, ret, "无法写入 MP4 头");
        goto cleanup;
    }

    packet = av_packet_alloc();
    if (!packet) {
        lk_set_message(error_out, "内存不足");
        goto cleanup;
    }

    while (av_read_frame(in, packet) >= 0) {
        int target_index = stream_map[packet->stream_index];
        if (target_index < 0) {
            av_packet_unref(packet);
            continue;
        }

        AVStream *source = in->streams[packet->stream_index];
        AVStream *target = out->streams[target_index];

        if (max_seconds > 0 && packet->pts != AV_NOPTS_VALUE) {
            double seconds = packet->pts * av_q2d(source->time_base);
            if (seconds > max_seconds) {
                av_packet_unref(packet);
                break;
            }
        }

        av_packet_rescale_ts(packet, source->time_base, target->time_base);
        packet->stream_index = target_index;

        ret = av_interleaved_write_frame(out, packet);
        av_packet_unref(packet);
        if (ret < 0) {
            lk_set_error(error_out, ret, "写入视频帧失败");
            goto cleanup;
        }
    }

    av_write_trailer(out);
    result = 0;

cleanup:
    if (packet) {
        av_packet_free(&packet);
    }
    av_dict_free(&options);
    if (out) {
        if (out->pb && !(out->oformat->flags & AVFMT_NOFILE)) {
            avio_closep(&out->pb);
        }
        avformat_free_context(out);
    }
    if (in) {
        avformat_close_input(&in);
    }
    free(stream_map);
    return result;
}

void lk_remux_free_error(char *error) {
    free(error);
}

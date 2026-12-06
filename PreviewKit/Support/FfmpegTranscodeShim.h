#ifndef LOOKKIT_FFMPEG_TRANSCODE_SHIM_H
#define LOOKKIT_FFMPEG_TRANSCODE_SHIM_H

#include <stdint.h>

/// 进度回调：seconds 是已经转码到的源时间（秒），opaque 由调用方传入。
typedef void (*lk_progress_callback)(double seconds, void *opaque);

/// 把任意 ffmpeg 能解码的视频转成 H.264 + AAC 的独立 MP4 分片。
/// 从 start_seconds 开始，只转 duration_seconds 秒；每段时间戳从 0 开始，
/// 可以按顺序交给 AVQueuePlayer 播放。
/// progress 可为 NULL；返回 0 表示成功，失败时 error_out 返回需要 free 的错误描述。
int lk_transcode_segment_to_mp4(const char *input, const char *output,
                                double start_seconds, double duration_seconds,
                                lk_progress_callback progress, void *progress_opaque,
                                char **error_out);

void lk_transcode_free_error(char *error);

/// 用 libavformat 读取媒体总时长（秒），读不到返回 0。
/// AVFoundation 对 MKV / WebM / AVI 经常给不出 duration，进度条需要这个值。
double lk_probe_duration_seconds(const char *path);

#endif

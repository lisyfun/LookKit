#ifndef LOOKKIT_FFMPEG_TRANSCODE_SHIM_H
#define LOOKKIT_FFMPEG_TRANSCODE_SHIM_H

#include <stdint.h>

/// 把任意 ffmpeg 能解码的视频转成 H.264 + AAC 的 MP4（只转前 max_seconds 秒）。
/// 返回 0 表示成功；失败时通过 error_out 返回需要 free 的错误描述。
int lk_transcode_to_mp4(const char *input, const char *output,
                        double max_seconds, char **error_out);

void lk_transcode_free_error(char *error);

#endif

#ifndef LOOKKIT_FFMPEG_REMUX_SHIM_H
#define LOOKKIT_FFMPEG_REMUX_SHIM_H

#ifdef __cplusplus
extern "C" {
#endif

/// 把任意容器重新封装成 MP4（不重新编码音视频流）。
/// 返回 0 成功；失败返回负值，并在 error_out 里放可读原因（需要 lk_remux_free_error 释放）。
int lk_remux_to_mp4(const char *input, const char *output,
                    double max_seconds, char **error_out);

void lk_remux_free_error(char *error);

#ifdef __cplusplus
}
#endif

#endif

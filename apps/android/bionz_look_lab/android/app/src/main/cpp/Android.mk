LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := bionz_raw
LOCAL_SRC_FILES := arw_decoder.cpp raw_video.cpp raw_video_jni.cpp
LOCAL_CPPFLAGS := -std=c++17 -O3 -ffast-math -fvisibility=hidden
LOCAL_LDLIBS := -llog
include $(BUILD_SHARED_LIBRARY)

# ProRes export: FFmpeg reduced to prores_ks and the mov muxer, LGPL 2.1, linked
# dynamically (docs/PRORES_FFMPEG.md). FFMPEG_PREFIX comes from build.gradle.kts,
# which builds it with tool/build_ffmpeg_prores.sh.
ifneq ($(FFMPEG_PREFIX),)
include $(CLEAR_VARS)
LOCAL_MODULE := avutil
LOCAL_SRC_FILES := $(FFMPEG_PREFIX)/lib/libavutil.so
LOCAL_EXPORT_C_INCLUDES := $(FFMPEG_PREFIX)/include
include $(PREBUILT_SHARED_LIBRARY)

include $(CLEAR_VARS)
LOCAL_MODULE := avcodec
LOCAL_SRC_FILES := $(FFMPEG_PREFIX)/lib/libavcodec.so
include $(PREBUILT_SHARED_LIBRARY)

include $(CLEAR_VARS)
LOCAL_MODULE := avformat
LOCAL_SRC_FILES := $(FFMPEG_PREFIX)/lib/libavformat.so
include $(PREBUILT_SHARED_LIBRARY)

include $(CLEAR_VARS)
LOCAL_MODULE := bionz_prores
LOCAL_SRC_FILES := prores/prores_writer.c prores/prores_jni.c
LOCAL_CFLAGS := -std=c11 -O2 -fvisibility=hidden -Wall -Wextra -Werror
LOCAL_SHARED_LIBRARIES := avformat avcodec avutil
LOCAL_LDFLAGS := -Wl,-z,max-page-size=16384
include $(BUILD_SHARED_LIBRARY)
endif

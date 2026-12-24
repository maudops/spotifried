TARGET := iphone:clang:latest:16.0
ARCHS := arm64
FINALPACKAGE := 1

SG_VERSION := $(or $(shell cat ../version.txt 2>/dev/null),0.0.0)
# The trace channels this build writes (../trace.txt, one per line or comma separated; Core/SGLog.h).
SG_TRACE := $(shell tr -s '[:space:]' ',' < ../trace.txt 2>/dev/null)
PACKAGE_VERSION := $(SG_VERSION)
# The phone driver (Sources/Diagnostics/Driver.m): 1 only in builds that carry FLEX (scripts/pipeline.sh).
SG_DRIVER ?= 0
# The remote link (Sources/Diagnostics/Remote.m): the relay's address and token, set only for FLEX test builds
# empty means no remote link.
SG_RELAY_URL ?=
SG_RELAY_TOKEN ?=

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := spotifyglass

spotifyglass_FILES := $(shell find Sources -name '*.m' -o -name '*.x' -o -name '*.swift' | sort)
spotifyglass_CFLAGS := -fobjc-arc -ISources -DSG_VERSION=\"$(SG_VERSION)\" -DSG_TRACE=\"$(SG_TRACE)\" -DSG_DRIVER=$(SG_DRIVER) -DSG_RELAY_URL=\"$(SG_RELAY_URL)\" -DSG_RELAY_TOKEN=\"$(SG_RELAY_TOKEN)\"
spotifyglass_FRAMEWORKS := UIKit QuartzCore UniformTypeIdentifiers MediaPlayer CoreImage AudioToolbox AVFoundation CoreVideo ImageIO CoreHaptics Accelerate Network CoreML CoreMotion CoreText NaturalLanguage PhotosUI Vision

spotifyglass_LOGOS_DEFAULT_GENERATOR := internal

SG_AUDIO := ../vendor/audio
spotifyglass_OBJ_FILES := $(SG_AUDIO)/build/ios/libsgaudio.a
Sources/Shared/AudioEffects/SGDSPCrossfeed.m_CFLAGS := -isystem $(SG_AUDIO)/libbs2b
Sources/Shared/AudioEffects/SGDSPLiveprog.m_CFLAGS := -isystem $(SG_AUDIO)/wdl/eel2

include $(THEOS_MAKE_PATH)/tweak.mk

spotifyglass.all.tweak.variables: sg-audio
.PHONY: sg-audio
sg-audio:
	@$(MAKE) --no-print-directory -C $(SG_AUDIO) PLATFORM=ios

before-all::
	@bash ../scripts/check-layers.sh Sources
	@python3 ../harness/style-engine/gen_bundled_themes.py >/dev/null   # themes-next/ into the build, never stale

TARGET := iphone:clang:latest:15.0
# Mail is an Apple app (arm64e), so this must be arm64e to load there.
ARCHS = arm64e
THEOS_PACKAGE_SCHEME ?= rootless
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = xz

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Mail26
Mail26_FILES = Tweak.x
Mail26_FRAMEWORKS = UIKit QuartzCore
Mail26_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-error

include $(THEOS_MAKE_PATH)/tweak.mk

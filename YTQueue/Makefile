ifeq ($(ROOTLESS),1)
THEOS_PACKAGE_SCHEME=rootless
else ifeq ($(ROOTHIDE),1)
THEOS_PACKAGE_SCHEME=roothide
endif

DEBUG=0
FINALPACKAGE=1
ARCHS = arm64
PACKAGE_VERSION = 0.7.4
TARGET := iphone:clang:16.5:13.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YTQueue
$(TWEAK_NAME)_FRAMEWORKS = UIKit Foundation
$(TWEAK_NAME)_CFLAGS = -fobjc-arc -DYTQ_VERSION=\"$(PACKAGE_VERSION)\"
$(TWEAK_NAME)_FILES = Tweak.x YTQueueManager.m YTQueueViewController.m YTQueueBar.m YTQueuePanel.m YTQueueSheet.m

include $(THEOS_MAKE_PATH)/tweak.mk

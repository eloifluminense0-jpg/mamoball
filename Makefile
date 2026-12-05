TARGET := iphone:clang:latest:14.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES = MamoBall

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MeuMacro
MeuMacro_FILES = Tweak.x MBAimLine.mm MBHumanMacro.mm
MeuMacro_FRAMEWORKS = UIKit QuartzCore
MeuMacro_CFLAGS = -fobjc-arc
MeuMacro_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk

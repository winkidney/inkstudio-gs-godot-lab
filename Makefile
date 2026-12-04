.DEFAULT_GOAL := help

GODOT ?= godot
WALLPAPER_DEPS ?= /tmp/ink-wallpaper-deps
WALLPAPER_PYTHON ?= $(or $(wildcard $(WALLPAPER_DEPS)/package-venv/bin/python),python3)
WALLPAPER_MODEL ?= $(WALLPAPER_DEPS)/face_landmarker.task
WALLPAPER_CAMERA ?= $(or $(INK_WALLPAPER_CAMERA),/dev/video0)
WALLPAPER_RESOLUTION ?= $(or $(INK_WALLPAPER_RESOLUTION),1280x720)
WALLPAPER_PORT ?= 49385
WALLPAPER_MODE ?=
DEBUG ?= 0

.PHONY: help wallpaper wallpaper-synthetic

help:
	@printf '%s\n' 'make wallpaper            Preview s19 with webcam tracking' \
		'make wallpaper-synthetic  Preview s19 with a simulated head pose' \
		'DEBUG=1                   Show tracking diagnostics and F3 tuning' \
		'WALLPAPER_MODE=translate  Use wide lateral tracking for this launch'

define launch_wallpaper
godot_path=$$(command -v "$(GODOT)") || { printf '%s\n' 'Godot not found. Set GODOT=/path/to/godot.' >&2; exit 2; }; \
exec "$(WALLPAPER_PYTHON)" tools/wallpaper/tracker.py --launch --godot "$$godot_path" \
	--project godot --resolution "$(WALLPAPER_RESOLUTION)" --port "$(WALLPAPER_PORT)" \
	$(if $(filter 1,$(DEBUG)),--wallpaper-debug) \
	$(if $(strip $(WALLPAPER_MODE)),--wallpaper-mode "$(WALLPAPER_MODE)") $(1)
endef

wallpaper:
	@test -r "$(WALLPAPER_MODEL)" || { printf '%s\n' 'Face Landmarker model not found. Set WALLPAPER_MODEL=/path/to/face_landmarker.task.' >&2; exit 2; }
	@$(call launch_wallpaper,--model "$(WALLPAPER_MODEL)" --camera "$(WALLPAPER_CAMERA)")

wallpaper-synthetic:
	@$(call launch_wallpaper,--synthetic)

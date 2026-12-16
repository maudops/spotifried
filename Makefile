# Entry points; the real work is in scripts/. IPA defaults to the first file in ipa/.
IPA ?= $(firstword $(wildcard ipa/*.ipa))

# Include the Safari link opener unless SAFARI=0 is requested.
SAFARI ?= 1
SAFARI_ARG := $(if $(filter 0,$(SAFARI)),--no-safari,)

# A local install is renamed and re-iconed so it is told apart from a released app on the home screen.
DEV_NAME ?= Spotifried.dev
DEV_ICON ?= icons/dev-icon.png

.PHONY: release install
release:  ## unsigned IPA into out/
	bash ./scripts/pipeline.sh $(IPA) $(SAFARI_ARG) --no-flex
install:  ## build, sign (.signing.env), install on the phone over USB
	bash ./scripts/pipeline.sh $(IPA) $(SAFARI_ARG) --install --no-flex --name "$(DEV_NAME)" --icon "$(DEV_ICON)" -o out/Spotifried.dev.ipa

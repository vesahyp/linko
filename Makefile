# Linko: dev, checks, the touch playthrough. The game deploys from GitHub
# Actions on every push to main (.github/workflows/deploy.yml); nothing here
# deploys.
#
#   make dev           # vite dev server, also on the LAN for a phone
#   make build         # production build -> dist/
#   make preview       # build, then serve it locally
#   make check         # typecheck + build + sim-check + screen-check + playthrough: what a commit needs green
#   make sim-check     # the planet's rules, the waves, the hand's runs, headless
#   make balance       # the hand plays RUNS runs to WAVES waves, one line each (RUNS ?= 12 WAVES ?= 12)
#   make setup         # after a fresh clone: packages and Playwright
#   make shots-setup   # install Playwright and Chromium (the browser targets run it when it is missing)
#   make playthrough   # the hand plays on an emulated iPhone by real touches, on video (SEED ?= 7 UPTO ?= 3 stages)
#   make sheets        # frame sheets of the last playthrough, twelve frames each
#   make boss-shots    # each boss mid-fight on an emulated iPhone, into shots/bosses/
#   make icons         # the home-screen PNG icons from public/icon.svg
#   make screen-check  # the play screen fills an iPhone in landscape, inside its safe area (shots/screen/)
#   make plan|apply    # terraform for the pixel host (infra/); apply writes .env.local
#   make deploy-pixel  # upload public/t.gif (no-store) to the pixel bucket

.PHONY: plan apply env deploy-pixel setup dev build preview check sim-check balance shots-setup playthrough sheets boss-shots icons screen-check

# What a fresh clone needs before the other targets work. Safe to rerun:
# each step runs only when its marker is missing. Playwright is not in
# package.json (shots-setup adds it with --no-save), so every target that
# drives a browser runs shots-setup first when node_modules/playwright is
# missing.
setup: ## after a fresh clone: npm packages, Playwright
	@for t in node npm; do \
	  command -v $$t >/dev/null || { echo "missing $$t: brew bundle --file ~/Repositories/personal-backup/Brewfile"; exit 1; }; \
	done
	@test -d node_modules || npm ci --no-fund --no-audit
	@$(MAKE) -s node_modules/playwright

node_modules/playwright:
	$(MAKE) shots-setup

dev:
	npm run dev

build:
	npm run build

preview: build
	npm run preview

check:
	npm run typecheck
	npm run build
	npm run sim-check
	$(MAKE) screen-check
	$(MAKE) playthrough

sim-check:
	npm run sim-check

RUNS ?= 12
WAVES ?= 12
balance:
	npm run balance -- $(RUNS) $(WAVES)

shots-setup:
	npm install --no-save playwright && npx playwright install chromium

SEED ?= 7
UPTO ?= 3
# the iPhone 15's safe area in landscape: the notch side, the other side, the top, the home bar
SAFE ?= 59,59,0,21
playthrough: | node_modules/playwright
	SEED=$(SEED) WAVES=$(UPTO) SAFE=$(SAFE) node scripts/playthrough.mjs

FROM ?=
TO ?=
sheets: | node_modules/playwright
	node scripts/sheet.mjs $(FROM) $(TO)

boss-shots: | node_modules/playwright
	node scripts/boss-shots.mjs

icons: | node_modules/playwright
	node scripts/icons.mjs

screen-check: | node_modules/playwright
	node scripts/screen-check.mjs

# The pixel host (infra/): the tracker's beacons land in its CloudFront logs.
# The game itself deploys from GitHub Actions; nothing else here deploys.
PROFILE ?=
PROF     = $(if $(PROFILE),AWS_PROFILE=$(PROFILE) ,)
AWS      = $(PROF)aws
TF       = $(PROF)terraform -chdir=infra

plan:
	$(TF) init
	$(TF) plan -out=tfplan

apply:
	$(TF) apply tfplan
	$(MAKE) env

infra/.terraform:
	$(TF) init -input=false >/dev/null

# VITE_PIXEL_URL for local builds; the Pages deploy reads the same value
# from the repository variable of that name.
env: | infra/.terraform
	@printf 'VITE_PIXEL_URL=%s\n' "$$($(TF) output -raw pixel_url)" > .env.local
	@cat .env.local

# The pixel must never cache: every beacon has to reach the origin so the
# request (and its query string) lands in the CloudFront access logs.
deploy-pixel: | infra/.terraform
	@BUCKET=$$($(TF) output -raw bucket_name); \
	DIST=$$($(TF) output -raw distribution_id); \
	$(AWS) s3 cp public/t.gif "s3://$$BUCKET/t.gif" --cache-control "no-store" --content-type "image/gif"; \
	$(AWS) cloudfront create-invalidation --distribution-id "$$DIST" --paths "/t.gif" >/dev/null; \
	echo "✓ pixel live at $$($(TF) output -raw pixel_url)"

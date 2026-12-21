.PHONY:  setup-venv setup-test test unit-test modinput-test clean-build build package run help \
	docs setup-docs docs-fetch docs-sync docs-build docs-clean docs-refresh

PYTHON_PATH ?= python3.13
VENV_COMMAND := $(PYTHON_PATH) -m venv

VENV := .venv
UCC_GEN := $(VENV)/bin/ucc-gen
SRC_PATH := package
OUTPUT_PATH := output
DIST_PATH := dist

# A root globalConfig.json supplies UCC metadata. Other builds use app.manifest.
UCC_CONFIG := $(wildcard globalConfig.json)
JSON_METADATA := $(or $(UCC_CONFIG),$(SRC_PATH)/app.manifest)
JSON_FIELDS := $(if $(UCC_CONFIG),.meta,.info.id)
APP_NAME = $$(jq -er \
	'($(JSON_FIELDS).name | strings | select(. != "." and . != ".." and test("\\A[A-Za-z0-9_.-]+\\z"))) \
	// error("Missing or invalid add-on name")' "$(JSON_METADATA)")
APP_VERSION = $$(jq -er \
	'($(JSON_FIELDS).version | strings | select(. != "." and . != ".." and test("\\A[A-Za-z0-9_.+-]+\\z"))) \
	// error("Missing or invalid add-on version")' "$(JSON_METADATA)")
# Resolve APP_NAME before using this path so a metadata error stops the recipe.
OUTPUT_BUILD_PATH := $(OUTPUT_PATH)/$$app_name

SPLUNK_HOST ?= localhost
SPLUNK_HEC_TOKEN ?= 00000000-0000-0000-0000-000000000000
SPLUNK_USER ?= admin
SPLUNK_PASSWORD ?= Chang3d!

MODINPUT_TEST_PREPARE ?= true
RUN_PREPARE ?= true

# Extract target names and their ## descriptions for make help.
define PRINT_HELP_PYSCRIPT
import re, sys

for line in sys.stdin:
	match = re.match(r'^([a-zA-Z_-]+):.*?## (.*)$$', line)
	if match:
		target, help = match.groups()
		print("%-20s %s" % (target, help))
endef
export PRINT_HELP_PYSCRIPT

help:
	@cat $(MAKEFILE_LIST) | python3 -c "$$PRINT_HELP_PYSCRIPT"

# ── Documentation ────────────────

DOCS_TOOLS_REPO ?= git@github.com:splunk-platform-apps/.github.git
DOCS_TOOLS_REF ?= main
DOCS_TOOLS_DIR := .docs_site/tooling
DOCS_TOOL := $(DOCS_TOOLS_DIR)/documentation/app-docs.sh

DOCS_CONTENT ?= docs
DOCS_LOCAL_DIR ?= website
DOCS_HOST ?= localhost
DOCS_PORT ?= 3000
NPM ?= npm
export DOCS_CONTENT DOCS_LOCAL_DIR DOCS_HOST DOCS_PORT NPM

docs-fetch: ## Fetch or refresh the shared docs template
	@if [ -d "$(DOCS_TOOLS_DIR)/.git" ]; then \
		git -C "$(DOCS_TOOLS_DIR)" pull --ff-only origin "refs/heads/$(DOCS_TOOLS_REF)"; \
	else \
		git clone --depth 1 --sparse --branch "$(DOCS_TOOLS_REF)" -- "$(DOCS_TOOLS_REPO)" "$(DOCS_TOOLS_DIR)"; \
	fi
	@if [ ! -f "$(DOCS_TOOL)" ]; then \
		git -C "$(DOCS_TOOLS_DIR)" sparse-checkout set -- documentation; \
	fi
	bash "$(DOCS_TOOL)" fetch "$(CURDIR)"

docs-refresh: docs-fetch ## Refresh the shared docs tooling without building

docs-sync: docs-fetch ## Assemble the docs site from the template and app files
	bash "$(DOCS_TOOL)" sync "$(CURDIR)"

setup-docs: docs-sync ## Assemble the docs site and install its dependencies
	bash "$(DOCS_TOOL)" setup "$(CURDIR)"

docs-build: setup-docs ## Build the static docs site
	bash "$(DOCS_TOOL)" build "$(CURDIR)"

docs: docs-build ## Build and serve the docs site locally
	bash "$(DOCS_TOOL)" serve "$(CURDIR)"

docs-clean: ## Remove generated docs files and installed dependencies
	@if [ -f "$(DOCS_TOOL)" ]; then \
		bash "$(DOCS_TOOL)" clean "$(CURDIR)"; \
	fi

# ── Build ──────────────────────────

setup-venv: ## Create Python virtual environment
	$(VENV_COMMAND) $(VENV)
	. $(VENV)/bin/activate && pip install --upgrade splunk-add-on-ucc-framework

build: $(if $(UCC_CONFIG),setup-venv,clean-build) ## Build a UCC or Add-On Builder add-on
	@set -e; app_name=$(APP_NAME); \
	if [ -n "$(UCC_CONFIG)" ]; then \
		version=$(APP_VERSION); \
		"$(UCC_GEN)" build --ta-version="$$version"; \
	else \
		mkdir -p "$(OUTPUT_BUILD_PATH)"; \
		cp -R "$(SRC_PATH)"/* "$(OUTPUT_BUILD_PATH)/"; \
	fi

package: build ## Build and write the add-on archive to dist/
	@set -e; app_name=$(APP_NAME); \
	mkdir -p "$(DIST_PATH)"; \
	if [ -n "$(UCC_CONFIG)" ]; then \
		"$(UCC_GEN)" package --path "$(OUTPUT_BUILD_PATH)" -o "$(DIST_PATH)"; \
	else \
		version=$(APP_VERSION); \
		COPYFILE_DISABLE=1 tar \
			--exclude='.DS_Store' --exclude='.git*' --exclude='*.yml' \
			--exclude='.vscode' \
			--exclude='__pycache__' \
			--exclude='node_modules' --exclude='.venv' \
			--exclude='.env' --exclude="$$app_name/local" --exclude="$$app_name/metadata/local.meta" \
			-C "$(OUTPUT_PATH)" -zcf "$(DIST_PATH)/$$app_name-$$version.tar.gz" -- "$$app_name/"; \
	fi


# ── Clean ──────────────────────────

# Keep recursive deletion inside the add-on's own build directory.
clean-build: ## Remove this add-on's build directory from output/
	@set -e; app_name=$(APP_NAME); \
	if [ -L "$(OUTPUT_PATH)" ] || [ -L "$(OUTPUT_BUILD_PATH)" ] || \
		{ [ -e "$(OUTPUT_BUILD_PATH)" ] && [ ! -d "$(OUTPUT_BUILD_PATH)" ]; }; then \
		echo "Expected a build directory at $(OUTPUT_BUILD_PATH) without a symbolic link" >&2; \
		exit 1; \
	fi; \
	rm -rf -- "$(OUTPUT_BUILD_PATH)"

# ── Docker Development ─────────────────────────

run: ## Run add-on in docker container
	$(RUN_PREPARE)
	@if [ -f "docker-compose.yml" ]; then \
		( \
			app_name=$(APP_NAME) || exit 1; \
			export SPLUNK_APP_ID="$$app_name"; \
			export SPLUNK_APP_PACKAGE="$(OUTPUT_BUILD_PATH)"; \
			export SPLUNK_HEC_TOKEN="$(SPLUNK_HEC_TOKEN)"; \
			export SPLUNK_USER="$(SPLUNK_USER)"; \
			export SPLUNK_PASSWORD="$(SPLUNK_PASSWORD)"; \
			docker compose up -d; \
			echo "Waiting for Splunk to be ready..."; \
			until docker compose logs splunk 2>&1 | grep -q "Ansible playbook complete"; do sleep 1; printf "."; done; \
			echo " SPLUNK READY"; \
		); \
	else \
		echo "Skipping: docker-compose.yml file not found"; \
	fi

# ── Tests ─────────────────────────

setup-test: ## Create the test environment and install dependencies
	$(VENV_COMMAND) "$(VENV)"
	@if [ -f tests/test-requirements.txt ]; then \
		"$(VENV)/bin/python" -m pip install -r tests/test-requirements.txt; \
	fi

test: unit-test ## Run default test suite (unit tests)

unit-test: $(if $(wildcard tests/unit/.),setup-test) ## Run unit tests
	@if [ -d "tests/unit" ]; then \
		"$(VENV)/bin/python" -m pytest -v tests/unit; \
	else \
		echo "Skipping: tests/unit directory not found"; \
	fi

modinput-test: $(if $(wildcard tests/modinput_functional/.),setup-test) ## Run modinput functional tests
	$(if $(wildcard tests/modinput_functional/.),$(MODINPUT_TEST_PREPARE))
	@if [ -d "tests/modinput_functional" ]; then \
		"$(VENV)/bin/python" -m pytest -vvv -n 1 \
			--splunk-type=external \
			--splunk-hec-token="$(SPLUNK_HEC_TOKEN)" \
			--splunk-user="$(SPLUNK_USER)" \
			--splunk-password="$(SPLUNK_PASSWORD)" \
			--password="$(SPLUNK_PASSWORD)" \
			--splunk-web-scheme=https \
			--splunk-host="$(SPLUNK_HOST)" \
			tests/modinput_functional; \
	else \
		echo "Skipping: tests/modinput_functional directory not found"; \
	fi

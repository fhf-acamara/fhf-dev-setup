SHELL := /bin/bash
.DEFAULT_GOAL := help

# ── Generic: MFA session + CodeArtifact plumbing (no project-specific facts) ──────────
# Each project that installs packages from CodeArtifact adds
#   skills/dev-setup/catalog/<project>/codeartifact.mk
# defining <project>.domain/.repo/.format/.pkg/.dir and <project>.install (see the
# fhf-los-dashboard one). Its shell snippet runs after MFA login with $$token and $$url set.

PROFILE   := fhf-mfa
REGION    := us-east-1
CA_OWNER  := 248429493463
DURATION  := 43200
WORKSPACE ?= $(or $(shell cat $(HOME)/.config/fhf-dev-setup/workspace 2>/dev/null),$(abspath $(CURDIR)/..))
CATALOG   := $(CURDIR)/skills/dev-setup/catalog
REPO_DIR  ?=
CA_REPO   ?=
CODE      ?=
PROJECT   ?=

CA_PROJECTS := $(sort $(patsubst $(CATALOG)/%/codeartifact.mk,%,$(wildcard $(CATALOG)/*/codeartifact.mk)))
include $(wildcard $(CATALOG)/*/codeartifact.mk)

ifeq (mfa,$(firstword $(MAKECMDGOALS)))
  CODE    := $(or $(word 2,$(MAKECMDGOALS)),$(CODE))
  PROJECT := $(or $(word 3,$(MAKECMDGOALS)),$(PROJECT))
  $(foreach w,$(wordlist 2,3,$(MAKECMDGOALS)),$(eval $(w):;@:))
endif
# Only one project has CodeArtifact packages: it is the default.
ifeq (,$(PROJECT))
  ifeq (1,$(words $(CA_PROJECTS)))
    PROJECT := $(CA_PROJECTS)
  endif
endif

# The chosen project's settings (REPO_DIR / CA_REPO on the command line win).
CA_DOMAIN = $($(PROJECT).domain)
CA_REPO_  = $(or $(CA_REPO),$($(PROJECT).repo))
CA_FORMAT = $($(PROJECT).format)
CA_PKG    = $($(PROJECT).pkg)
CA_DIR    = $(or $(REPO_DIR),$($(PROJECT).dir))

AWS_MFA := aws --profile $(PROFILE) --region $(REGION)
CA_ARGS  = --domain $(CA_DOMAIN) --domain-owner $(CA_OWNER)
DENIED  := not authorized|AccessDenied|ResourceNotFound|Forbidden|Not Found|Unauthorized|\b40[134]\b

# Shell prelude for <project>.install (needs $$log): defines no_access/fail and sets $$token and $$url.
CA_PRELUDE = \
	no_access() { \
	  who=$$($(AWS_MFA) sts get-caller-identity --query Arn --output text 2>/dev/null || echo "your AWS IAM user"); \
	  echo "" >&2; \
	  echo "NO ACCESS to $(CA_PKG) in CodeArtifact: $$1" >&2; \
	  echo "Open a GEARS ticket requesting read access for $(PROJECT):" >&2; \
	  echo "  package    $(CA_PKG)" >&2; \
	  echo "  where      CodeArtifact domain $(CA_DOMAIN), repository $(CA_REPO_), account $(CA_OWNER), region $(REGION)" >&2; \
	  echo "  for        $$who" >&2; \
	  exit 3; \
	}; \
	fail() { if grep -qiE '$(DENIED)' "$$log"; then no_access "$$1"; fi; cat "$$log" >&2; exit 1; }; \
	token=$$($(AWS_MFA) codeartifact get-authorization-token $(CA_ARGS) \
	  --query authorizationToken --output text 2>"$$log") || fail "cannot get an authorization token"; \
	url=$$($(AWS_MFA) codeartifact get-repository-endpoint $(CA_ARGS) --repository "$(CA_REPO_)" \
	  --format $(CA_FORMAT) --query repositoryEndpoint --output text 2>"$$log") \
	  || fail "repository $(CA_REPO_) not available"; \
	echo "installing dependencies of $(CA_DIR) from CodeArtifact $(CA_DOMAIN)/$(CA_REPO_)";

.PHONY: help mfa mfa-login mfa-logout

help:
	@echo "make mfa <MFA code> [project]   install a project's CodeArtifact packages"
	@echo "                                (MFA login, install, MFA logout)"
	@echo "projects: $(or $(CA_PROJECTS),none)$(if $(PROJECT), (default $(PROJECT)))"
	@echo "options: REPO_DIR=<path to the project>  CA_REPO=<CodeArtifact repository>"
	@echo "on failure make ends with 'Error N': 2 usage, 3 no access (open a GEARS ticket), 4 MFA login failed"

mfa:
	@[[ "$(CODE)" =~ ^[0-9]{6}$$ ]] || { echo "usage: make mfa <6-digit MFA code> [project]" >&2; exit 2; }
	@[[ -n "$(PROJECT)" ]] || { echo "which project? make mfa <code> <project>, one of: $(CA_PROJECTS)" >&2; exit 2; }
	@[[ " $(CA_PROJECTS) " == *" $(PROJECT) "* ]] \
	  || { echo "$(PROJECT) has no catalog/$(PROJECT)/codeartifact.mk; one of: $(CA_PROJECTS)" >&2; exit 2; }
	@[[ -d "$(CA_DIR)" ]] || { echo "$(PROJECT) not found at $(CA_DIR); clone it or pass REPO_DIR=<path>" >&2; exit 2; }
	@set -o pipefail; log=$$(mktemp); \
	trap 'rm -f "$$log"; $(MAKE) --no-print-directory -C "$(CURDIR)" mfa-logout' EXIT; \
	$(MAKE) --no-print-directory mfa-login CODE="$(CODE)" \
	  || { echo "MFA login failed: wrong or expired code? Run again with a fresh code." >&2; exit 4; }; \
	$(CA_PRELUDE) $($(PROJECT).install)

mfa-login:
	@[[ "$(CODE)" =~ ^[0-9]{6}$$ ]] || { echo "usage: make mfa-login CODE=<6-digit MFA code>" >&2; exit 2; }
	@set -o pipefail; serial=$$(aws iam list-mfa-devices --profile default --query 'MFADevices[0].SerialNumber' --output text); \
	aws sts get-session-token --profile default --duration-seconds $(DURATION) \
	  --serial-number "$$serial" --token-code "$(CODE)" \
	  --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken,Expiration]' --output text \
	| { read -r k s t e && \
	    aws configure set aws_access_key_id "$$k" --profile $(PROFILE) && \
	    aws configure set aws_secret_access_key "$$s" --profile $(PROFILE) && \
	    aws configure set aws_session_token "$$t" --profile $(PROFILE) && \
	    aws configure set region $(REGION) --profile $(PROFILE) && \
	    echo "MFA session saved to AWS profile $(PROFILE), valid until $$e"; }

mfa-logout:
	@perl -0pi -e 's/^\[(profile )?$(PROFILE)\][^\[]*//mg' \
	  "$${AWS_SHARED_CREDENTIALS_FILE:-$$HOME/.aws/credentials}" "$${AWS_CONFIG_FILE:-$$HOME/.aws/config}" 2>/dev/null || true
	@! aws configure list-profiles | grep -qx $(PROFILE) && echo "MFA session removed (profile $(PROFILE))"

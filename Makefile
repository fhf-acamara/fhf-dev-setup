SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

PROFILE   := fhf-mfa
REGION    := us-east-1
CA_DOMAIN := dev-nlos
CA_OWNER  := 248429493463
DURATION  := 43200
PKG       := @fhf/fhf-react-components
WORKSPACE ?= $(or $(shell cat $(HOME)/.config/fhf-dev-setup/workspace 2>/dev/null),$(abspath $(CURDIR)/..))
REPO_DIR  ?= $(WORKSPACE)/fhf-los-dashboard
CA_REPO   ?=
CODE      ?=

AWS_MFA := aws --profile $(PROFILE) --region $(REGION)
CA_ARGS := --domain $(CA_DOMAIN) --domain-owner $(CA_OWNER)
DENIED  := not authorized|AccessDenied|ResourceNotFound|Forbidden|Not Found|Unauthorized|\b40[134]\b

ifeq (mfa,$(firstword $(MAKECMDGOALS)))
  CODE := $(word 2,$(MAKECMDGOALS))
  ifneq (,$(CODE))
    $(eval $(CODE):;@:)
  endif
endif

.PHONY: help mfa mfa-login mfa-logout

help:
	@echo "make mfa <MFA code>    install $(PKG) into $(REPO_DIR) from CodeArtifact"
	@echo "                       (MFA login, yarn install, MFA logout)"
	@echo "options: REPO_DIR=<path to fhf-los-dashboard>  CA_REPO=<CodeArtifact repository>"
	@echo "on failure make ends with 'Error N': 2 usage, 3 no access (open a GEARS ticket), 4 MFA login failed"

mfa:
	@[[ "$(CODE)" =~ ^[0-9]{6}$$ ]] || { echo "usage: make mfa <6-digit MFA code>" >&2; exit 2; }
	@[[ -f "$(REPO_DIR)/package.json" ]] || { echo "fhf-los-dashboard not found at $(REPO_DIR); clone it or pass REPO_DIR=<path>" >&2; exit 2; }
	@set -o pipefail; log=$$(mktemp); \
	trap 'rm -f "$$log"; $(MAKE) --no-print-directory -C "$(CURDIR)" mfa-logout' EXIT; \
	no_access() { \
	  who=$$($(AWS_MFA) sts get-caller-identity --query Arn --output text 2>/dev/null || echo "your AWS IAM user"); \
	  echo "" >&2; \
	  echo "NO ACCESS to $(PKG) in CodeArtifact: $$1" >&2; \
	  echo "Open a GEARS ticket requesting read access to fhf-react-components:" >&2; \
	  echo "  package    $(PKG)" >&2; \
	  echo "  where      CodeArtifact domain $(CA_DOMAIN), account $(CA_OWNER), region $(REGION)" >&2; \
	  echo "  for        $$who" >&2; \
	  exit 3; \
	}; \
	fail() { if grep -qiE '$(DENIED)' "$$log"; then no_access "$$1"; fi; cat "$$log" >&2; exit 1; }; \
	$(MAKE) --no-print-directory mfa-login CODE="$(CODE)" \
	  || { echo "MFA login failed: wrong or expired code? Run again with a fresh code." >&2; exit 4; }; \
	token=$$($(AWS_MFA) codeartifact get-authorization-token $(CA_ARGS) --query authorizationToken --output text 2>"$$log") \
	  || fail "cannot get an authorization token"; \
	repo="$(CA_REPO)"; \
	if [[ -z "$$repo" ]]; then \
	  repos=$$($(AWS_MFA) codeartifact list-repositories-in-domain $(CA_ARGS) --query 'repositories[].name' --output text 2>"$$log" | tr '\t' '\n') \
	    || fail "cannot list repositories (or pass CA_REPO=<name> if you know it)"; \
	  n=$$(printf '%s' "$$repos" | grep -c . || true); \
	  [[ $$n -eq 1 ]] || { echo "found $$n repositories in $(CA_DOMAIN); run again with CA_REPO=<name>:" >&2; echo "$$repos" >&2; exit 2; }; \
	  repo=$$repos; \
	fi; \
	url=$$($(AWS_MFA) codeartifact get-repository-endpoint $(CA_ARGS) --repository "$$repo" --format npm \
	  --query repositoryEndpoint --output text 2>"$$log") \
	  || fail "repository $$repo not available"; \
	echo "installing dependencies of $(REPO_DIR) from CodeArtifact repository $$repo"; \
	if ! ( cd "$(REPO_DIR)" && FHF_COMPONENTS_CODEARTIFACT_TOKEN="$$token" FHF_COMPONENTS_CODEARTIFACT_URL="$$url" \
	       YARN_ENABLE_IMMUTABLE_INSTALLS=false yarn install ) 2>&1 | tee "$$log"; then \
	  if grep -q 'fhf-react-components' "$$log" && grep -qiE '$(DENIED)' "$$log"; then no_access "yarn could not download it"; fi; \
	  exit 1; \
	fi; \
	version=$$(cd "$(REPO_DIR)" && node -p "require('./node_modules/$(PKG)/package.json').version" 2>/dev/null) \
	  || { echo "yarn install finished but $(PKG) is not in node_modules" >&2; exit 1; }; \
	echo "installed $(PKG) $$version"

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

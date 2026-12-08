# fhf-los-dashboard: @fhf/fhf-react-components from the FRONT-END CodeArtifact domain.
# Source of truth: fhf-react-components/env.aws (what the library publishes to).
# Not dev-nlos: that is the back-end domain (the 'codearton' helper, Maven/Python).
# Included by the root Makefile; used by: make mfa <code> fhf-los-dashboard

fhf-los-dashboard.domain := fhf-react-packages
fhf-los-dashboard.repo   := FHF-React-Packages
fhf-los-dashboard.format := npm
fhf-los-dashboard.pkg    := @fhf/fhf-react-components
fhf-los-dashboard.dir    := $(WORKSPACE)/fhf-los-dashboard

# Runs after CA_PRELUDE: $$token, $$url, $$log, no_access and fail are set.
fhf-los-dashboard.install = \
	[[ -f "$(CA_DIR)/package.json" ]] || { echo "no package.json in $(CA_DIR)" >&2; exit 2; }; \
	if ! ( cd "$(CA_DIR)" && FHF_COMPONENTS_CODEARTIFACT_TOKEN="$$token" FHF_COMPONENTS_CODEARTIFACT_URL="$$url" \
	       YARN_ENABLE_IMMUTABLE_INSTALLS=false yarn install ) 2>&1 | tee "$$log"; then \
	  if grep -q 'fhf-react-components' "$$log" && grep -qiE '$(DENIED)' "$$log"; then no_access "yarn could not download it"; fi; \
	  exit 1; \
	fi; \
	version=$$(cd "$(CA_DIR)" && node -p "require('./node_modules/$(CA_PKG)/package.json').version" 2>/dev/null) \
	  || { echo "yarn install finished but $(CA_PKG) is not in node_modules" >&2; exit 1; }; \
	echo "installed $(CA_PKG) $$version"

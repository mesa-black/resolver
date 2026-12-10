# The resolver's cryptographic inventory and the dating of its rules, as the
# other BlackMesa repositories publish theirs: signed by this repository's key,
# dated by three authorities in three jurisdictions, anchored in Bitcoin.
# Sablier runs from a release, in the image its own Makefile pins, with the key
# mounted read-only; the key never enters the repository: its public halves are
# in sablier.json, its private halves in ~/.sablier.
.PHONY: help endorse audit rules anchor

ENGINE ?= podman
SABLIER_DIR ?= ../sablier
SABLIER_KEY ?= $(HOME)/.sablier/resolver.key
SABLIER_IMAGE ?= php:8.5-cli-alpine@sha256:1b413e16d0cb7eeba41057586d782e662f99079f2f260e368b0d64169e966404
SABLIER = $(ENGINE) run --rm -i -e HOME=/tmp -v "$(CURDIR):/app" -v "$(abspath $(SABLIER_DIR)):/sablier:ro" \
	-v "$(dir $(SABLIER_KEY)):/keys:ro" -w /app $(SABLIER_IMAGE) php /sablier/bin/sablier
KEY_IN = /keys/$(notdir $(SABLIER_KEY))
TSA ?= http://time.certum.pl,http://timestamp.globalsign.com/tsa/r6advanced1,http://timestamp.digicert.com
ANCHOR ?= opentimestamps

# The files that state the rules (README.md, "The rules"). `make rules` anchors
# each one in Bitcoin as it stands: a proof beside it, <file>.ots, that this
# exact content existed at that block. Run it at every change of rule.
RULES = deploy/unbound.conf deploy/networkpolicy.yaml deploy/peers.conf deploy/wg-up.sh

# A report that names a version it was not built from is the first thing this
# tool refuses: sablier must stand exactly on a release tag, clean.
# UNRELEASED=1 for a local run that is not meant to be published.
SABLIER_RELEASED = v=$$(sed -n "s/^ *public const \(string \)\{0,1\}NUMBER = '\([^']*\)';.*/\2/p" $(SABLIER_DIR)/src/Version.php); \
	 tag=$$(git -C $(SABLIER_DIR) describe --exact-match --tags HEAD 2>/dev/null || true); \
	 if [ -z "$(UNRELEASED)" ] && { [ "$$tag" != "v$$v" ] || [ -n "$$(git -C $(SABLIER_DIR) status --porcelain)" ]; }; then \
		echo "✗ sablier is not at a clean release ($$v, HEAD $${tag:-untagged}): check out the tag, or UNRELEASED=1"; exit 1; \
	 fi; printf '  sablier %s (%s)\n' "$$v" "$$tag"

help:
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | sed 's/:.*## /\t/'

endorse: ## Sign sablier.json, the declaration and its rules, with the repository's key
	@test -f "$(SABLIER_KEY)" || { echo "✗ signing key not found: $(SABLIER_KEY)"; exit 1; }
	@$(SABLIER) endorse sablier.json --sign=$(KEY_IN) --lang=fr

# One rendering per language, each with its own timestamp tokens. The signature
# covers the findings, not the page, so the three carry the same digest.
audit: ## Write the signed, timestamped cryptographic inventory into audit/
	@test -f "$(SABLIER_KEY)" || { echo "✗ signing key not found: $(SABLIER_KEY)"; exit 1; }
	@$(SABLIER_RELEASED)
	@for lang in fr en es; do \
		dir=audit; [ "$$lang" = fr ] || dir=audit/$$lang; \
		mkdir -p "$$dir"; \
		$(SABLIER) scan . --out="$$dir/report.html" --audit="$$dir/audit.html" --pdf="$$dir/report.pdf" \
			--lang=$$lang --sign=$(KEY_IN) --timestamp=$(TSA) --anchor=$(ANCHOR) --quiet || exit 1; \
		test -s "$$dir/report.html.tsr" \
			|| { echo "✗ no token for $$lang: the inventory would claim a date nobody attests"; exit 1; }; \
	done
	@$(SABLIER) verify audit/report.html.sig --declare=sablier.json --lang=fr

rules: ## Anchor each file that states a rule in Bitcoin, as it stands now
	@for f in $(RULES); do $(SABLIER) anchor "$$f" --anchor=$(ANCHOR) --lang=fr || exit 1; done

# A fresh anchoring is a promise from the calendars, not a proof: they put
# their digests in a block every few hours. Run this some hours after `make
# audit` or `make rules`, and commit the proofs it completes.
anchor: ## Complete the Bitcoin anchoring of the inventory and the rules, hours later
	@for f in audit/report.html.ots audit/en/report.html.ots audit/es/report.html.ots $(addsuffix .ots,$(RULES)); do \
		test -f "$$f" || continue; \
		$(SABLIER) anchor "$$f" --lang=fr; \
	done

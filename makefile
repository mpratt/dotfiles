SHELL_SCRIPTS = $(shell for file in $$(find bin install bash tests -type f -not -path '*/__pycache__/*' -not -path '*/.*/*'); do \
	head -n 1 "$$file" | grep -qE '^#!.*\b(ba)?sh\b' && echo "$$file"; done)

.PHONY: setup uninstall environment test lint

setup:
	./install/setup.sh

uninstall:
	./install/uninstall.sh

environment:
	./install/environment.sh

test:
	@status=0; for test in tests/test_*.sh; do echo "== $$test"; bash "$$test" || status=1; done; \
	echo "== tests/test_*.py"; PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -p "test_*.py" || status=1; \
	exit $$status

lint:
	@command -v shellcheck > /dev/null || { echo "shellcheck is missing: sudo pacman -S shellcheck"; exit 1; }
	shellcheck $(SHELL_SCRIPTS)

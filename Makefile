# Local development for the ARO workshop showroom and ARO HCP automation.
#
# Prerequisites outside the venv: Azure CLI (`az`), logged-in or SP in
# automation/vars/local.yml, and Podman or Docker for `make workshop`.

SHELL := /bin/bash
ROOT := $(CURDIR)
PYTHON ?= $(shell command -v python3 2>/dev/null || command -v python 2>/dev/null)
VENV := $(ROOT)/.venv
PIP := $(VENV)/bin/pip
ANSIBLE_PLAYBOOK := $(VENV)/bin/ansible-playbook
ANSIBLE_GALAXY := $(VENV)/bin/ansible-galaxy
export ANSIBLE_COLLECTIONS_PATH := $(ROOT)/.cache/ansible/collections

LOCAL_VARS := automation/vars/local.yml
PLAYBOOK := automation/playbooks/aro-hcp.yml
GALAXY_REQ := automation/ansible/requirements.yml
WORKSHOP_URL := http://localhost:8443/index.html

.PHONY: help setup cluster destroy workshop build serve workshop-stop

.DEFAULT_GOAL := help

help: ## Show targets
	@printf '\nUsage: make <target>\n\nTargets:\n'
	@awk -F ':.*##' 'NF > 1 && /^[a-zA-Z0-9_.-]+:/ { printf "  %-14s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@echo ""
	@echo "First-time cluster: cp automation/vars/local.yml.example $(LOCAL_VARS)"
	@echo "Workshop preview:   $(WORKSHOP_URL)  (make workshop)"

setup: $(VENV)/bin/ansible-playbook ## Create venv; install Ansible and galaxy collections
	@mkdir -p "$(ANSIBLE_COLLECTIONS_PATH)"
	$(ANSIBLE_GALAXY) collection install -r "$(GALAXY_REQ)" -p "$(ANSIBLE_COLLECTIONS_PATH)"
	@echo "Setup complete. Activate: source $(VENV)/bin/activate"

$(VENV)/bin/ansible-playbook: requirements.txt $(GALAXY_REQ)
	@test -n "$(PYTHON)" || (echo "Python 3 not found; set PYTHON=/path/to/python3" && exit 1)
	$(PYTHON) -m venv "$(VENV)"
	$(PIP) install --upgrade pip
	$(PIP) install -r requirements.txt

cluster: setup ## Provision ARO HCP, Keycloak, Web Terminal, and Dev Spaces
	@test -f "$(LOCAL_VARS)" || { \
		echo "Missing $(LOCAL_VARS). Run: cp automation/vars/local.yml.example $(LOCAL_VARS)"; \
		exit 1; \
	}
	@command -v az >/dev/null || { echo "Azure CLI (az) required on PATH"; exit 1; }
	$(ANSIBLE_PLAYBOOK) "$(PLAYBOOK)"

destroy: setup ## Tear down ARO HCP cluster and resource group
	@test -f "$(LOCAL_VARS)" || { \
		echo "Missing $(LOCAL_VARS). Run: cp automation/vars/local.yml.example $(LOCAL_VARS)"; \
		exit 1; \
	}
	$(ANSIBLE_PLAYBOOK) "$(PLAYBOOK)" -e action=destroy

build: ## Build Antora site into ./www
	@chmod +x utilities/lab-build utilities/lab-serve 2>/dev/null || true
	./utilities/lab-build

serve: ## Serve ./www on port 8443 (Podman httpd container)
	@chmod +x utilities/lab-serve 2>/dev/null || true
	./utilities/lab-serve

workshop: build serve ## Build and serve the lab guide for browser preview
	@echo "Workshop: $(WORKSHOP_URL)"
	@command -v open >/dev/null 2>&1 && open "$(WORKSHOP_URL)" || true

workshop-stop: ## Stop the local httpd container serving the workshop
	@podman rm -f showroom-httpd 2>/dev/null || docker rm -f showroom-httpd 2>/dev/null || true
	@echo "Stopped workshop HTTP server (if it was running)."
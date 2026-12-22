NODES := n1 n2 n3
NODE_MEMORY ?= 2
# ansible-core 2.22 needs Python 3.13 or newer.
PYTHON ?= python3
VENV := .venv
export PATH := $(CURDIR)/$(VENV)/bin:$(PATH)
export ANSIBLE_COLLECTIONS_PATH := $(CURDIR)/$(VENV)/collections

.PHONY: up machines provision verify before after test-failure lint down

up: machines provision verify

$(VENV)/.ready: requirements.txt requirements.yml
	$(PYTHON) -m venv $(VENV)
	$(VENV)/bin/pip install --quiet --requirement requirements.txt
	$(VENV)/bin/ansible-galaxy collection install --requirements-file requirements.yml
	touch $@

machines:
	limactl start --tty=false --name=lb infra/lima/lb.yaml
	@pids=""; \
	for node in $(NODES); do \
		limactl start --tty=false --name=$$node --memory=$(NODE_MEMORY) infra/lima/node.yaml & \
		pids="$$pids $$!"; \
	done; \
	for pid in $$pids; do wait $$pid || exit 1; done

provision: $(VENV)/.ready
	ansible-playbook playbooks/provision.yml

verify: $(VENV)/.ready
	ansible-playbook playbooks/verify.yml

before: $(VENV)/.ready
	tests/measure.sh before ansible-playbook playbooks/reboot.yml

after: $(VENV)/.ready
	tests/measure.sh after ansible-playbook playbooks/patch.yml
	tests/check.sh after

test-failure: $(VENV)/.ready
	tests/node_failure.sh

lint: $(VENV)/.ready
	yamllint --strict .
	ansible-lint

down:
	limactl delete --force lb $(NODES)
	rm -f kubeconfig

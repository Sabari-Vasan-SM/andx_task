.PHONY: up seed test dsa load load-all down reset mobile-build mobile-test

SHELL := /bin/bash
COMPOSE := docker compose
HOST_TARGET ?= http://127.0.0.1:8080
TARGET ?= http://mock-api:8080
ROLE ?= mobile
PROFILE ?= baseline
EVIDENCE_DIR := evidence/load

# Build and start Docker services and wait for healthcheck readiness (idempotent, non-destructive)
up:
	@mkdir -p $(EVIDENCE_DIR)
	$(COMPOSE) up -d --build --wait mock-api

# Populate/verify deterministic demo data (idempotent)
seed: up
	@echo "Seeding deterministic fixture identities (alice, bob, sample load users)..."
	@curl -fsS $(HOST_TARGET)/health >/dev/null
	@curl -fsS -X POST $(HOST_TARGET)/__lab__/fault -H 'Content-Type: application/json' -d '{"userId":"alice","mode":"none"}' >/dev/null
	@curl -fsS -X POST $(HOST_TARGET)/__lab__/fault -H 'Content-Type: application/json' -d '{"userId":"bob","mode":"none"}' >/dev/null
	@curl -fsS "$(HOST_TARGET)/__lab__/stats?userId=alice" >/dev/null
	@curl -fsS "$(HOST_TARGET)/__lab__/stats?userId=bob" >/dev/null
	@curl -fsS -H "Authorization: Bearer lab-load-user-00000" "$(HOST_TARGET)/v1/account" >/dev/null
	@curl -fsS -H "Authorization: Bearer lab-load-user-09999" "$(HOST_TARGET)/v1/account" >/dev/null
	@echo "Seed complete: mock-api healthy at $(HOST_TARGET)"

# Run all automated tests (DSA + Flutter unit/widget/BLoC tests)
test: mobile-test

# JSON-lines scheduler adapter (stdin/stdout protocol in DATA-STRUCTURES.txt)
dsa:
	@cd app && dart bin/dsa_adapter.dart

# Run bounded load scenario (PROFILE=baseline|arrival|full|arrival-capacity; never silently defaults to 10,000 VUs)
load: up
	@mkdir -p $(EVIDENCE_DIR)
	$(COMPOSE) run --rm \
		-e TARGET=$(TARGET) \
		-e ROLE=$(ROLE) \
		-e PROFILE=$(PROFILE) \
		load run \
		--summary-export=/evidence/$(PROFILE)_summary.json \
		--out json=/evidence/$(PROFILE).json \
		/scripts/read-workload.js

# Run full required load & contention suite (baseline, arrival, write-contention, reconnect-burst)
load-all: reset seed
	@mkdir -p $(EVIDENCE_DIR)
	$(COMPOSE) run --rm -e TARGET=$(TARGET) -e ROLE=$(ROLE) -e PROFILE=baseline load run \
		--summary-export=/evidence/baseline_summary.json \
		--out json=/evidence/baseline.json \
		/scripts/read-workload.js
	$(COMPOSE) run --rm -e TARGET=$(TARGET) -e ROLE=$(ROLE) -e PROFILE=arrival load run \
		--summary-export=/evidence/arrival_summary.json \
		--out json=/evidence/arrival.json \
		/scripts/read-workload.js
	$(COMPOSE) run --rm -e TARGET=$(TARGET) -e CONTENTION_MODE=same-key load run \
		--summary-export=/evidence/write_same_key_summary.json \
		--out json=/evidence/write_same_key.json \
		/scripts/write-contention.js
	$(COMPOSE) run --rm -e TARGET=$(TARGET) -e CONTENTION_MODE=competing-keys load run \
		--summary-export=/evidence/write_competing_keys_summary.json \
		--out json=/evidence/write_competing_keys.json \
		/scripts/write-contention.js
	$(COMPOSE) run --rm -e TARGET=$(TARGET) -e STRATEGY=fixed -e CLIENTS=100 load run \
		--summary-export=/evidence/reconnect_fixed_summary.json \
		--out json=/evidence/reconnect_fixed.json \
		/scripts/reconnect-burst.js
	$(COMPOSE) run --rm -e TARGET=$(TARGET) -e STRATEGY=backoff -e CLIENTS=100 load run \
		--summary-export=/evidence/reconnect_backoff_summary.json \
		--out json=/evidence/reconnect_backoff.json \
		/scripts/reconnect-burst.js

# Stop services while preserving durable data
down:
	$(COMPOSE) down

# Destroy only this project's local test data (lab-data volume) and recreate clean service
reset:
	$(COMPOSE) down -v
	$(MAKE) up

# Build Android debug APK (requires Flutter SDK + Android SDK on host)
mobile-build:
	cd app && flutter build apk --debug

# Run Flutter & DSA test suites (requires Flutter/Dart SDK on host)
mobile-test:
	cd app && flutter test

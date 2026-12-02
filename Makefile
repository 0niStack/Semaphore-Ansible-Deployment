COMPOSE ?= podman-compose
BACKUP_DIR ?= backups

.PHONY: init up down restart logs ps pull backup restore

init:  ## Create .env with random secrets
	@test ! -f .env || (echo ".env already exists" && exit 1)
	@cp .env.example .env
	@sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$$(head -c24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c24)|" .env
	@sed -i "s|^SEMAPHORE_ADMIN_PASSWORD=.*|SEMAPHORE_ADMIN_PASSWORD=$$(head -c24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c20)|" .env
	@sed -i "s|^SEMAPHORE_ACCESS_KEY_ENCRYPTION=.*|SEMAPHORE_ACCESS_KEY_ENCRYPTION=$$(head -c32 /dev/urandom | base64)|" .env
	@chmod 600 .env
	@echo ".env created. Admin password: $$(grep ^SEMAPHORE_ADMIN_PASSWORD= .env | cut -d= -f2)"

up:
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

restart: down up

logs:
	$(COMPOSE) logs -f semaphore

ps:
	podman ps --filter name=semaphore

pull:
	$(COMPOSE) pull

backup:  ## Dump PostgreSQL to backups/
	@mkdir -p $(BACKUP_DIR)
	@. ./.env && podman exec semaphore-postgres pg_dump -U $$POSTGRES_USER $$POSTGRES_DB > $(BACKUP_DIR)/semaphore-$$(date +%F-%H%M).sql
	@echo "Saved to $(BACKUP_DIR)/ (also back up SEMAPHORE_ACCESS_KEY_ENCRYPTION from .env)"

restore:  ## make restore FILE=backups/xxx.sql
	@test -n "$(FILE)" || (echo "Usage: make restore FILE=backups/xxx.sql" && exit 1)
	@. ./.env && podman exec -i semaphore-postgres psql -U $$POSTGRES_USER $$POSTGRES_DB < $(FILE)

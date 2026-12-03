RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color
LICENCE_SERVER="https://cloud.uibakery.io/onpremise/license"

if [ -e .env ]; then
  LICENSE_KEY_LINE=$(grep -E -i -o 'UI_BAKERY_LICENSE_KEY=(.*)$' ./.env)
  curl -s -XPOST -H "Content-type: application/json" -d '{"event": "update", "key": "'"${LICENSE_KEY_LINE/UI_BAKERY_LICENSE_KEY=/}"'"}' $LICENCE_SERVER  &> /dev/null
fi

DOCKER_COMPOSE_COMMAND=""
I=`which docker-compose`
if [ -n "$I" ]; then
  DOCKER_COMPOSE_COMMAND="docker-compose"
else
  J=`docker compose version --short`
  if [ -n "$J" ]; then
    DOCKER_COMPOSE_COMMAND="docker compose"
  fi
fi


generate_password() {
  LC_ALL=C tr -cd "A-Za-z0-9" < /dev/urandom | head -c 32 | xargs -0
}

env_has_value() {
  grep -q -E "^$1=" .env
}

append_env_value() {
  if [ -n "$(tail -c 1 .env)" ]; then
    echo "" >> .env
  fi
  echo "$1=$2" >> .env
}

container_is_running() {
  [ "$(sudo docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" == "true" ]
}

# Installs created before setup.sh generated database passwords still use bakery/root.
replace_default_database_passwords() {
  if [ ! -e .env ]; then
    return
  fi

  if ! env_has_value UI_BAKERY_DB_PASSWORD; then
    if container_is_running db; then
      local db_password root_password
      db_password=$(generate_password)
      root_password=$(generate_password)
      if printf "ALTER USER IF EXISTS 'root'@'localhost' IDENTIFIED BY '%s', 'root'@'%%' IDENTIFIED BY '%s', 'bakery'@'%%' IDENTIFIED BY '%s';\n" "$root_password" "$root_password" "$db_password" \
        | sudo docker exec -i -e MYSQL_PWD=root db mysql -u root; then
        append_env_value UI_BAKERY_DB_PASSWORD "$db_password"
        printf "${GREEN}Replaced the default MySQL passwords${NC}\n"
      else
        printf "${RED}Could not replace the default MySQL passwords. Set a new password for the MySQL bakery user and save it as UI_BAKERY_DB_PASSWORD in .env${NC}\n"
      fi
    else
      printf "${RED}The db container is not running, so the default MySQL passwords were kept. Start UI Bakery and run update.sh again${NC}\n"
    fi
  fi

  if ! env_has_value UI_BAKERY_INTERNAL_DATABASE_PASSWORD; then
    if container_is_running bakery-db; then
      local internal_database_password
      internal_database_password=$(generate_password)
      if printf "ALTER ROLE bakery PASSWORD '%s';\n" "$internal_database_password" \
        | sudo docker exec -i bakery-db psql -q -v ON_ERROR_STOP=1 -U bakery -d bakery; then
        append_env_value UI_BAKERY_INTERNAL_DATABASE_PASSWORD "$internal_database_password"
        printf "${GREEN}Replaced the default internal database password${NC}\n"
      else
        printf "${RED}Could not replace the default internal database password. Set a new password for the bakery-db bakery role and save it as UI_BAKERY_INTERNAL_DATABASE_PASSWORD in .env${NC}\n"
      fi
    else
      printf "${RED}The bakery-db container is not running, so the default internal database password was kept. Start UI Bakery and run update.sh again${NC}\n"
    fi
  fi
}

printf "Docker compose restart requires sudo permissions\n"

if [ -e docker-compose.yml ]; then
  cp docker-compose.yml docker-compose_old.yml
  curl -s -k -L -o docker-compose.yml https://raw.githubusercontent.com/uibakery/self-hosted/main/docker-compose.yml

  sudo $DOCKER_COMPOSE_COMMAND build --pull
  if sudo $DOCKER_COMPOSE_COMMAND pull; then
    replace_default_database_passwords
    sudo $DOCKER_COMPOSE_COMMAND up -d
  fi
  sudo docker image prune -a -f
fi

if [ -e docker-compose-external-db.yml ]; then
  cp docker-compose-external-db.yml docker-compose-external-db_old.yml
  curl -s -k -L -o docker-compose-external-db.yml https://raw.githubusercontent.com/uibakery/self-hosted/main/docker-compose-external-db.yml

  sudo $DOCKER_COMPOSE_COMMAND -f docker-compose-external-db.yml build --pull
  sudo $DOCKER_COMPOSE_COMMAND update.sh -f docker-compose-external-db.yml pull && sudo $DOCKER_COMPOSE_COMMAND -f docker-compose-external-db.yml up -d
  sudo docker image prune -a -f
fi

printf "${GREEN}UI Bakery update is done!${NC}\n"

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


printf "Docker compose restart requires sudo permissions\n"

if [[ -f docker-compose.yml || -f docker-compose-external-db.yml ]]; then
  existing_signing_key=$(grep -E '^UI_BAKERY_AUTOMATION_SIGNING_KEY=' .env | tail -n 1 | cut -d '=' -f 2-)
  existing_verification_key=$(grep -E '^UI_BAKERY_AUTOMATION_VERIFICATION_KEY=' .env | tail -n 1 | cut -d '=' -f 2-)
  automation_signing_key=${existing_signing_key}
  if [ -z "${automation_signing_key}" ]; then
    automation_signing_key=$(
      set -o pipefail
      openssl genpkey -algorithm ED25519 | openssl pkcs8 -topk8 -nocrypt -outform DER | openssl base64 -A
    ) || exit $?
  fi
  automation_verification_key=$(
    set -o pipefail
    printf '%s' "${automation_signing_key}" | openssl base64 -A -d | openssl pkey -inform DER -pubout -outform DER | openssl base64 -A
  ) || exit $?

  if [ -n "${existing_verification_key}" ] && [ "${existing_verification_key}" != "${automation_verification_key}" ]; then
    printf "${RED}Automation signing and verification keys do not match.${NC}\n" >&2
    exit 1
  fi
  if [ -z "${existing_signing_key}" ]; then
    printf '\nUI_BAKERY_AUTOMATION_SIGNING_KEY=%s\n' "${automation_signing_key}" >> .env || exit $?
  fi
  if [ -z "${existing_verification_key}" ]; then
    printf '\nUI_BAKERY_AUTOMATION_VERIFICATION_KEY=%s\n' "${automation_verification_key}" >> .env || exit $?
  fi
fi

if [ -e docker-compose.yml ]; then
  cp docker-compose.yml docker-compose_old.yml
  curl -s -k -L -o docker-compose.yml https://raw.githubusercontent.com/uibakery/self-hosted/main/docker-compose.yml

  sudo $DOCKER_COMPOSE_COMMAND build --pull
  sudo $DOCKER_COMPOSE_COMMAND pull &&
    sudo $DOCKER_COMPOSE_COMMAND up -d bakery-back &&
    sudo $DOCKER_COMPOSE_COMMAND up -d || exit $?
  sudo docker image prune -a -f
fi

if [ -e docker-compose-external-db.yml ]; then
  cp docker-compose-external-db.yml docker-compose-external-db_old.yml
  curl -s -k -L -o docker-compose-external-db.yml https://raw.githubusercontent.com/uibakery/self-hosted/main/docker-compose-external-db.yml

  sudo $DOCKER_COMPOSE_COMMAND -f docker-compose-external-db.yml build --pull
  sudo $DOCKER_COMPOSE_COMMAND -f docker-compose-external-db.yml pull &&
    sudo $DOCKER_COMPOSE_COMMAND -f docker-compose-external-db.yml up -d bakery-back &&
    sudo $DOCKER_COMPOSE_COMMAND -f docker-compose-external-db.yml up -d || exit $?
  sudo docker image prune -a -f
fi

printf "${GREEN}UI Bakery update is done!${NC}\n"

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color
LICENCE_SERVER="https://cloud.uibakery.io/onpremise/license"
GET_KEY_LINK="https://cloud.uibakery.io/settings/on-premise-license"


if [ -z "${SESSION_ID}" ];
then
  SESSION_ID=$(LC_ALL=C tr -cd "A-Za-z0-9" < /dev/urandom | head -c 42 | xargs -0)
  curl --connect-timeout 10 --max-time 20 -s -XPOST -H "Content-type: application/json" -d '{"event": "start_custom", "session": "'"${SESSION_ID}"'"}' $LICENCE_SERVER  &> /dev/null
fi

printf "${CYAN}Starting UI Bakery configuration...\n${NC}"

printf "Enter PORT[3030]:\n"
while read port; do
  test "$port" == "" && break
  if (( $port > 1 )) && (( $port < 65536 ))
  then
    break
  else
    printf "${RED}PORT isn't valid!${NC}\n"
  fi
  printf "Enter PORT[3030]:"
done
port=${port:-3030}
printf "PORT: ${port}\n\n"


printf "Enter server URL[http://localhost]:\n"
while read url; do
  test "$url" == "" && break
  regex='(https?|ftp|file)://[-A-Za-z0-9\+&@#/%?=~_|!:,.;]*[-A-Za-z0-9\+&@#/%=~_|]'
  if [[ $url =~ $regex ]]
  then
    break
  else
    printf "${RED}URL isn't valid!${NC}\n"
  fi
  printf "Enter server URL[http://localhost]:"
done
url=${url:-http://localhost}
printf "URL: ${url}\n\n"

generate_secret() {
  LC_ALL=C tr -cd "A-Za-z0-9" < /dev/urandom | head -c "$1" | xargs -0
}

existing_env_value() {
  if [ -e .env ]; then
    grep -E "^$1=" .env | tail -n 1 | cut -d '=' -f 2-
  fi
}

existing_or_generated_secret() {
  local value
  value=$(existing_env_value "$1")
  echo "${value:-$(generate_secret "$2")}"
}

jwt_secret=$(existing_or_generated_secret UI_BAKERY_JWT_SECRET 42)
jwt_service_account_secret=$(existing_or_generated_secret UI_BAKERY_JWT_SERVICE_ACCOUNT_SECRET 55)
jwt_refresh_secret=$(existing_or_generated_secret UI_BAKERY_JWT_REFRESH_SECRET 42)
credentials_secret=$(existing_or_generated_secret UI_BAKERY_CREDENTIALS_SECRET 32)
datasource_payload_secret=$(existing_or_generated_secret UI_BAKERY_DATASOURCE_PAYLOAD_SECRET 32)
project_private_key_secret=$(existing_or_generated_secret UI_BAKERY_PROJECT_PRIVATE_KEY_SECRET 32)
auth_device_info_secret=$(existing_or_generated_secret UI_BAKERY_AUTH_DEVICE_INFO_SECRET 32)
mfa_secret=$(existing_or_generated_secret UI_BAKERY_MFA_SECRET 32)
python_signing_key=$(existing_env_value UI_BAKERY_PYTHON_RUNTIME_SIGNING_KEY)
python_verification_key=$(existing_env_value UI_BAKERY_PYTHON_RUNTIME_VERIFICATION_KEY)
compose_file=$(existing_env_value COMPOSE_FILE)

automation_signing_key=$(existing_env_value UI_BAKERY_AUTOMATION_SIGNING_KEY)
if [ -z "${automation_signing_key}" ]; then
  automation_signing_key=$(
    set -o pipefail
    openssl genpkey -algorithm ED25519 -outform DER | openssl base64 -A
  ) || exit $?
fi
automation_verification_key=$(
  set -o pipefail
  printf '%s' "${automation_signing_key}" | openssl base64 -A -d | openssl pkey -inform DER -pubout -outform DER | openssl base64 -A
) || exit $?

# An existing install keeps its database passwords: its database volumes were initialized with them.
if [ -e .env ]; then
  db_password=$(existing_env_value UI_BAKERY_DB_PASSWORD)
  internal_database_password=$(existing_env_value UI_BAKERY_INTERNAL_DATABASE_PASSWORD)
else
  db_password=$(generate_secret 32)
  internal_database_password=$(generate_secret 32)
fi

if [ -e .env ]; then
  cp .env .env_old
fi


echo "UI_BAKERY_VERSION=latest" > .env
echo "UI_BAKERY_APP_SERVER_NAME=${url}:${port}" >> .env
echo "UI_BAKERY_PORT=${port}" >> .env
echo "UI_BAKERY_JWT_SECRET=${jwt_secret}" >> .env
echo "UI_BAKERY_JWT_SERVICE_ACCOUNT_SECRET=${jwt_service_account_secret}" >> .env
echo "UI_BAKERY_JWT_REFRESH_SECRET=${jwt_refresh_secret}" >> .env
echo "UI_BAKERY_CREDENTIALS_SECRET=${credentials_secret}" >> .env
echo "UI_BAKERY_DATASOURCE_PAYLOAD_SECRET=${datasource_payload_secret}" >> .env
echo "UI_BAKERY_PROJECT_PRIVATE_KEY_SECRET=${project_private_key_secret}" >> .env
echo "UI_BAKERY_AUTH_DEVICE_INFO_SECRET=${auth_device_info_secret}" >> .env
echo "UI_BAKERY_MFA_SECRET=${mfa_secret}" >> .env
echo "UI_BAKERY_AUTOMATION_SIGNING_KEY=${automation_signing_key}" >> .env
echo "UI_BAKERY_AUTOMATION_VERIFICATION_KEY=${automation_verification_key}" >> .env
if [ -n "${python_signing_key}" ]; then
  echo "UI_BAKERY_PYTHON_RUNTIME_SIGNING_KEY=${python_signing_key}" >> .env
fi
if [ -n "${python_verification_key}" ]; then
  echo "UI_BAKERY_PYTHON_RUNTIME_VERIFICATION_KEY=${python_verification_key}" >> .env
fi
if [ -n "${compose_file}" ]; then
  echo "COMPOSE_FILE=${compose_file}" >> .env
fi
echo "UI_BAKERY_INTERNAL_API_URL=http://bakery-back:8080" >> .env
if [ -n "${db_password}" ]; then
  echo "UI_BAKERY_DB_PASSWORD=${db_password}" >> .env
fi
if [ -n "${internal_database_password}" ]; then
  echo "UI_BAKERY_INTERNAL_DATABASE_PASSWORD=${internal_database_password}" >> .env
fi

printf "${CYAN}License setup\n${NC}"
printf "Register and generate an on-premise license key:\n"
printf "${GET_KEY_LINK}\n\n"
printf "Enter license key:\n"
while read license; do
  test "$license" != "" && break
  printf "${RED}License key is required!${NC}\n"
  printf "Enter license key:"
done

echo "UI_BAKERY_LICENSE_KEY=${license}" >> .env

curl --connect-timeout 15 --max-time 20 -s -XPOST -H "Content-type: application/json" -d '{"event": "license", "session": "'"${SESSION_ID}"'", "key": "'"${license}"'"}' $LICENCE_SERVER  &> /dev/null


if [ -e .env ]; then
  printf "${CYAN}Finishing up installation...${NC}\n"
  LICENSE_KEY_LINE=$(grep -E -i -o 'UI_BAKERY_LICENSE_KEY=(.*)$' ./.env)
  curl --connect-timeout 15 --max-time 20 -s -XPOST -H "Content-type: application/json" -d '{"event": "finish", "session": "'"${SESSION_ID}"'", "key": "'"${LICENSE_KEY_LINE/UI_BAKERY_LICENSE_KEY=/}"'"}' $LICENCE_SERVER &> /dev/null
fi

printf "${GREEN}Running UI Bakery at ${url}:${port}${NC}\n"

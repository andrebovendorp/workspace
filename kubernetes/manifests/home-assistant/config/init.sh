#!/bin/sh
set -eu

if [ ! -f /config/configuration.yaml ]; then
  echo "Configuration file not found, creating a new one"
  cp /config-templates/configuration.yaml /config/configuration.yaml
fi

if [ ! -f /config/automations.yaml ]; then
  echo "Automations file not found, creating a new one"
  printf '[]\n' > /config/automations.yaml
fi

if [ ! -f /config/scripts.yaml ]; then
  echo "Scripts file not found, creating a new one"
  touch /config/scripts.yaml
fi

if [ ! -f /config/scenes.yaml ]; then
  echo "Scenes file not found, creating a new one"
  touch /config/scenes.yaml
fi

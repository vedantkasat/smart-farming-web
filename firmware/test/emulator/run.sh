#!/usr/bin/env bash
# Runs the firmware's Firebase code against the local Auth and Realtime
# Database emulators with the project's real security rules.
# Needs: g++, Java 11+, and firebase-tools (npm i -g firebase-tools).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
# The emulator only reads rules inside this folder: copy the project's own.
cp ../../../firebase/database.rules.json build/database.rules.json
FW=../..
g++ -std=c++17 -O1 -g -Wall -Wextra -Werror -o build/emulator_test \
  emulator_test.cpp ../host/main.cpp \
  $FW/src/core/*.cpp $FW/src/net/*.cpp
# demo-* project ids never touch a real Firebase project.
firebase emulators:exec --project demo-smart-farming --only auth,database ./build/emulator_test

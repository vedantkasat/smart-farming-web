# PC tests for the firmware's decision logic, fault detection, Firebase sync
# and alert code (no ESP32 needed):   make -C firmware/test/host test
CXX ?= g++
CXXFLAGS ?= -std=c++17 -O1 -g -Wall -Wextra -Werror
FW := ../..
SRC := $(wildcard $(FW)/src/core/*.cpp) $(wildcard $(FW)/src/net/*.cpp) $(wildcard *.cpp)
BUILD := build

$(BUILD)/tests: $(SRC) $(wildcard $(FW)/src/core/*.h) $(wildcard $(FW)/src/net/*.h) check.h
	@mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) -DDATA_DIR='"$(abspath $(FW)/test/data)"' -o $@ $(SRC)

test: $(BUILD)/tests
	./$(BUILD)/tests

# Same tests with AddressSanitizer and UBSan (memory and undefined-behaviour
# errors). maybe-uninitialized is off here only: GCC warns falsely inside
# std::regex when sanitizers are on.
asan:
	$(MAKE) BUILD=build-asan CXXFLAGS="$(CXXFLAGS) -Wno-maybe-uninitialized -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer" test

clean:
	rm -rf build build-asan

.PHONY: test asan clean

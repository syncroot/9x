# SPDX-License-Identifier: Apache-2.0

SHELL := /bin/zsh

.PHONY: build test verify package github-release distribution \
	signed-distribution install clean

build:
	./scripts/build.sh

test: build
	./tests/run.sh

verify: build
	./scripts/release-check.sh

package: build
	./scripts/package.sh --development

github-release:
	./scripts/package.sh --github

distribution: github-release

signed-distribution:
	./scripts/package.sh --apple

install: build
	./scripts/install.sh

clean:
	/bin/rm -rf ./build

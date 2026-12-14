#!/bin/bash
# usage: setup-base.sh <repo> <base-commit> <dest>   (git archive of scripts + harnesses)
set -e
"$(type -P mkdir)" -p "$3"
git -C "$1" archive "$2" scripts harnesses | tar -x -C "$3"

#!/bin/bash
set -u
project="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ $# -gt 0 ]]; then
    input="$1"
else
    if ! input="$(osascript -e 'POSIX path of (choose file with prompt "选择要朗读的 PDF、TXT、Markdown 或章节 JSON")')"; then
        exit 0
    fi
fi
"$project/audiobook" create "$input" --ocr missing
result=$?
if [[ -t 0 ]]; then
    printf '\n%s' '按回车键关闭。'
    read -r reply
fi
exit "$result"

#!/bin/bash

MAIN_DIR="deploy"
HTML_DIR="$MAIN_DIR"
CSS_DIR="$MAIN_DIR/assets/css"
JS_DIR="$MAIN_DIR/assets/js"
IMAGES_DIR="$MAIN_DIR/assets/images"

rm -rf "$MAIN_DIR"
mkdir -p "$HTML_DIR" "$CSS_DIR" "$JS_DIR" "$IMAGES_DIR"

find "./website" -type f | while read file; do
    filename=$(basename "$file")
    ext="${filename##*.}"

    case "$ext" in
        html|htm)
            dir="$HTML_DIR"
            sed -i -e 's|href="\([^"]*\)"|href="\1"|g' "$file"
            sed -i -e 's|src="\([^"]*\)"|src="\1"|g' "$file"
            ;;
        css)
            dir="$CSS_DIR"
            ;;
        js)
            dir="$JS_DIR"
            ;;
        jpg|png|gif|svg)
            dir="$IMAGES_DIR"
            ;;
    esac

    cp "$file" "$dir/$filename"

    if [[ "$ext" == "html" || "$ext" == "htm" ]]; then
        sed -i -e "s|href=['\"]\(.*\)\.css['\"]|href='assets/css/\1.css'|g" "$file"
        sed -i -e "s|src=['\"]\(.*\)\.js['\"]|src='assets/js/\1.js'|g" "$file"
        sed -i -e "s|src=['\"]\(.*\)\.\(jpg\|png\|gif\|svg\)['\"]|src='assets/images/\1.\2'|g" "$file"
        sed -i -e "s|href=['\"]\(.*\)\.html['\"]|href='\1.html'|g" "$file"
    fi
done

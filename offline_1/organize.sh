#!/usr/bin/bash

if [ $# -lt 4 ]; then
    echo "Usage: $0 <submissions_dir> <target_dir> <tests_dir> <answers_dir> [OPTIONS]"
    echo "Options:"
    echo "  -v          : verbose mode"
    echo "  -noexecute  : skip execution and matching"
    echo "  -nolc       : skip line count"
    echo "  -nocc       : skip comment count"
    echo "  -nofc       : skip function count"
    exit 1
fi

SUBMISSIONS_DIR="$1"
TARGET_DIR="$2"
TESTS_DIR="$3"
ANSWERS_DIR="$4"
shift 4

VERBOSE=0
NO_EXECUTE=0
NO_LINE_COUNT=0
NO_COMMENT_COUNT=0
NO_FUNCTION_COUNT=0

while [ $# -gt 0 ]; do
    case "$1" in
        -v) VERBOSE=1 ;;
        -noexecute) NO_EXECUTE=1 ;;
        -nolc) NO_LINE_COUNT=1 ;;
        -nocc) NO_COMMENT_COUNT=1 ;;
        -nofc) NO_FUNCTION_COUNT=1 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

mkdir -p "$TARGET_DIR"/{C,C++,Python,Java}

CSV_HEADER="student_id,student_name,language"
[ $NO_EXECUTE -eq 0 ] && CSV_HEADER="$CSV_HEADER,matched,not_matched"
[ $NO_LINE_COUNT -eq 0 ] && CSV_HEADER="$CSV_HEADER,line_count"
[ $NO_COMMENT_COUNT -eq 0 ] && CSV_HEADER="$CSV_HEADER,comment_count"
[ $NO_FUNCTION_COUNT -eq 0 ] && CSV_HEADER="$CSV_HEADER,function_count"

echo "$CSV_HEADER" > "$TARGET_DIR/result.csv"

count_c_functions() {
    file=$1
    in_function=0
    count=0
    
    while IFS= read -r line; do
        [[ "$line" =~ ^[[:space:]]*$ || "$line" =~ ^[[:space:]]*\# ]] && continue
        
        if [[ "$line" =~ ^[[:space:]]*[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]+[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*\( ]]; then
            ((count++))
            in_function=1
        elif [[ "$line" =~ [^\\]\{ && "$in_function" -eq 0 ]]; then
            ((count++))
            in_function=1
        fi
        
        [[ "$line" =~ [^\\]\} ]] && in_function=0
    done < "$file"
    
    echo "$count"
}

count_java_methods() {
    file=$1
    temp_file=$(mktemp)
    sed -e 's/".*"//g' -e "s/'.*'//g" -e 's/\/\/.*//g' -e 's/\/\*.*\*\///g' "$file" > "$temp_file"
    
    awk '
    BEGIN { count = 0; }
    /^\s*$/ { next; }
    /^\s*[{}]\s*$/ { next; }
    /^\s*(public|protected|private|static|final|synchronized|abstract|native|strictfp)\s+.*\(.*\)\s*[;{]/ {
        if ($0 !~ /=\s*.*\(.*\)/) {
            count++;
        }
    }
    /^\s*[A-Za-z_][A-Za-z0-9_]*\s*\(.*\)\s*[;{]/ {
        if ($0 !~ /(;|=\s*.*\(.*\))$/ && $0 !~ /(if|while|for|switch|catch)\s*\(/) {
            count++;
        }
    }
    END { print count; }
    ' "$temp_file"
    
    rm "$temp_file"
}

count_python_functions() {
    file=$1
    grep -c '^\s*\(async\s\+\)\?def\s\+[a-zA-Z_][a-zA-Z0-9_]*\s*(' "$file"
}

count_comments() {
    file=$1
    lang=$2
    total=0
    
    temp_file=$(mktemp)
    sed 's/"[^"]*"//g; s/'\''[^'\'']*'\''//g' "$file" > "$temp_file"
    
    if [[ "$lang" == "Python" ]]; then
        single_line=$(grep -Ec '^[[:space:]]*#' "$temp_file")
        inline_comments=$(grep -Ec '[^#]+#' "$temp_file")
        total=$((single_line + inline_comments))
    else
        single_line=$(grep -Ec '//' "$temp_file")
        block_comments=$(grep -Ec '/\*.*\*/' "$temp_file")
        total=$((single_line + block_comments))
    fi
    
    rm "$temp_file"
    echo $total
}

for zip_file in "$SUBMISSIONS_DIR"/*.zip; do
    filename=$(basename "$zip_file")
    roll=${filename%.zip}
    name="${roll%%_*}"
    roll="${roll##*_}"

    [ $VERBOSE -eq 1 ] && echo "Processing $name ($roll)"

    unzip_dir="$SUBMISSIONS_DIR/$roll"
    mkdir -p "$unzip_dir"
    unzip -oq "$zip_file" -d "$unzip_dir" 2>/dev/null

    src_file=$(find "$unzip_dir" -type f -regextype posix-extended -regex ".*\.(c|cpp|py|java)$" -print -quit)

    if [[ -z "$src_file" ]]; then
        [ $VERBOSE -eq 1 ] && echo "No source file found for $roll"
        continue
    fi

    ext="${src_file##*.}"
    case "$ext" in
        c)
            lang="C"
            dir="$TARGET_DIR/C/$roll"
            mainfile="main.c"
            outfile="main.out"
            ;;
        cpp)
            lang="C++"
            dir="$TARGET_DIR/C++/$roll"
            mainfile="main.cpp"
            outfile="main.out"
            ;;
        py)
            lang="Python"
            dir="$TARGET_DIR/Python/$roll"
            mainfile="main.py"
            outfile=""
            ;;
        java)
            lang="Java"
            dir="$TARGET_DIR/Java/$roll"
            mainfile="Main.java"
            outfile="Main.class"
            ;;
    esac

    mkdir -p "$dir"
    cp "$src_file" "$dir/$mainfile"

    lines=""
    comments=""
    functions=""

    [ $NO_LINE_COUNT -eq 0 ] && lines=$(wc -l < "$dir/$mainfile" | awk '{print $1}')
    [ $NO_COMMENT_COUNT -eq 0 ] && comments=$(count_comments "$dir/$mainfile" "$lang")
    
    if [ $NO_FUNCTION_COUNT -eq 0 ]; then
        case "$lang" in
            C|C++) functions=$(count_c_functions "$dir/$mainfile") ;;
            Java) functions=$(count_java_methods "$dir/$mainfile") ;;
            Python) functions=$(count_python_functions "$dir/$mainfile") ;;
        esac
    fi

    matched=0
    not_matched=0

    if [ $NO_EXECUTE -eq 0 ]; then
        compile_success=1
        case "$lang" in
            C)
                gcc "$dir/$mainfile" -o "$dir/$outfile" 2>/dev/null
                [ $? -ne 0 ] && compile_success=0
                ;;
            C++)
                g++ "$dir/$mainfile" -o "$dir/$outfile" 2>/dev/null
                [ $? -ne 0 ] && compile_success=0
                ;;
            Java)
                javac "$dir/$mainfile" 2>/dev/null
                [ $? -ne 0 ] && compile_success=0
                ;;
        esac

 if [[ "$lang" == "Python" || $compile_success -eq 1 ]]; then
    matched=0
    not_matched=0

    if [[ "$lang" == "Java" ]]; then
        if ! javac "$dir/$mainfile" 2>/dev/null; then
            not_matched=5
            continue
        fi
    fi

    for test_file in "$TESTS_DIR"/test*.txt; do
        [[ -f "$test_file" ]] || continue
        test_num=$(basename "$test_file" | grep -oE '[0-9]+')
        out_file="$dir/out$test_num.txt"
        ans_file="$ANSWERS_DIR/ans$test_num.txt"

        case "$lang" in
            C|C++)
                "$dir/$outfile" < "$test_file" > "$out_file" 2>/dev/null
                ;;
            Python)
                python3 "$dir/$mainfile" < "$test_file" > "$out_file" 2>/dev/null
                ;;
            Java)
                java -cp "$dir" Main < "$test_file" > "$out_file" 2>/dev/null
                ;;
        esac

        if [[ -f "$out_file" && -f "$ans_file" ]]; then
            if diff -q "$out_file" "$ans_file" >/dev/null; then
                ((matched++))
            else
                ((not_matched++))
            fi
        else
            ((not_matched++))
        fi
    done
fi

    fi

    CSV_LINE="$roll,\"$name\",$lang"
    [ $NO_EXECUTE -eq 0 ] && CSV_LINE="$CSV_LINE,$matched,$not_matched"
    [ $NO_LINE_COUNT -eq 0 ] && CSV_LINE="$CSV_LINE,$lines"
    [ $NO_COMMENT_COUNT -eq 0 ] && CSV_LINE="$CSV_LINE,$comments"
    [ $NO_FUNCTION_COUNT -eq 0 ] && CSV_LINE="$CSV_LINE,$functions"
    
    
    echo "$CSV_LINE" >> "$TARGET_DIR/result.csv"

    rm -rf "$unzip_dir"
done

[ $VERBOSE -eq 1 ] && echo "Processing complete. Results saved to $TARGET_DIR/result.csv"
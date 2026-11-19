#!/bin/sh
# Gate: static analysis. Baseline: pipe-to-shell and eval in tracked scripts/workflows/hooks. Enhanced: semgrep.
# (sast.sh itself, kit or installed copy, is excluded: it contains the patterns.)
pat='(curl|wget)[^|]*\|[ ]*(sudo )?(ba)?sh|(ba)?sh[ ]+<\([ ]*(curl|wget)|(^|;|&&|\|\|)[ ]*eval '
hits=$(git grep -nE "$pat" -- '*.sh' '*.yml' '*.yaml' 'core/hooks/*' '.claude/hooks/*' ':!core/gates/sast.sh' ':!.sdlc/gates/sast.sh' 2>&1); rc=$?
[ $rc -gt 1 ] && { echo "scan error: $hits"; exit 1; }
[ $rc -eq 0 ] && { echo "risky pattern (pipe-to-shell or eval):"; echo "$hits" | head -5; exit 1; }
command -v semgrep >/dev/null 2>&1 || { echo "baseline ok; semgrep missing"; exit 3; }
semgrep --config auto --error --quiet . >/dev/null 2>&1 || { echo "semgrep findings"; exit 1; }
echo "baseline + semgrep ok"

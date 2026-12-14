# Soft status arrow (mint green / soft brick red)
function toon {
  echo -n "%(?.%F{114}.%F{167})➜%f "
}

# Soft Python venv (amber/sand)
function python_virtualenv_info {
  if [ -n "$VIRTUAL_ENV" ]; then
    echo " %F{215}($(basename "$VIRTUAL_ENV"))%f"
  fi
}

# Main prompt
# 242 = soft slate gray for brackets
# 222 = sand yellow / vanilla for date
# 110 = pastel blue for user@host
# 151 = sage green / muted cyan for path
PROMPT='%F{242}[ %F{222}%D %t %F{242}] [ %F{110}%n@%m%F{242}: %F{151}%~ $(git_prompt_info)$(python_virtualenv_info)%F{242} ]%f
$(toon)$ '

# Softer Git theme
# 114 = soft sage green
# 167 = coral / brick red
ZSH_THEME_GIT_PROMPT_PREFIX="%F{114}("
ZSH_THEME_GIT_PROMPT_SUFFIX="%F{114})"
ZSH_THEME_GIT_PROMPT_CLEAN="%F{114}✔"
ZSH_THEME_GIT_PROMPT_DIRTY="%F{167}✗"

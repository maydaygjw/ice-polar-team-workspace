# Source this file in bash or zsh from the workspace, then call load_ops_env dev|prod.
# Environment values are maintained in this skill directory.

load_ops_env() {
  local script_path skill_dir env_name env_file load_status=0 had_allexport=0

  if [[ -n "${BASH_VERSION:-}" ]]; then
    script_path="${BASH_SOURCE[0]}"
  elif [[ -n "${ZSH_VERSION:-}" ]]; then
    eval 'script_path="${(%):-%x}"'
  else
    script_path="$0"
  fi
  skill_dir="$(cd -- "$(dirname -- "$script_path")/.." && pwd)" || return 1
  env_name="${1:-}"
  case "$env_name" in
    dev|prod) ;;
    *)
      echo "Usage: load_ops_env dev|prod" >&2
      return 1
      ;;
  esac

  env_file="$skill_dir/environments/$env_name.env"
  if [[ ! -f "$env_file" ]]; then
    echo "Environment configuration not found for: $env_name" >&2
    return 1
  fi

  case "$-" in
    *a*) had_allexport=1 ;;
  esac
  # Clear log paths that may be left over from a previous environment.
  unset YSHOP_SERVER_LOG_FILE YSHOP_LOG_FILE YSHOP_ACCESS_LOG_FILE \
    YSHOP_ACCESS_STD_OUT YSHOP_ACCESS_JOB_LOG_FILE
  set -a
  # shellcheck source=/dev/null
  source "$env_file" || load_status=$?
  if [[ "$had_allexport" -eq 0 ]]; then
    set +a
  fi
  if [[ "$load_status" -ne 0 ]]; then
    return "$load_status"
  fi
  export YSHOP_SERVER_LOG_FILE="${YSHOP_SERVER_LOG_FILE:-${YSHOP_LOG_FILE:-}}"
  echo "Loaded environment: $env_name"
}

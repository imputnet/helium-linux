#!/usr/bin/env bash
set -euo pipefail

_base_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && cd .. && pwd)"
_image="chromium-builder:trixie-slim"

# match host user to avoid permission issues on bind mount
_user_uidgid="$(id -u):$(id -g)"
_docker_image_args=()

if [ "$_user_uidgid" != "0:0" ]; then
    _docker_image_args+=(--build-arg "UID=$(id -u)")
    _docker_image_args+=(--build-arg "GID=$(id -g)")
fi

if [ -z "${_use_existing_image:-}" ]; then
    echo "building docker image '${_image}'"
    cd "${_base_dir}/docker" && \
        docker buildx build --load \
            -t "${_image}" \
            -f ./build.Dockerfile \
            "${_docker_image_args[@]}" .
else
    echo "using existing docker image '${_image}'"
fi

# choose entrypoint: CI or local
_entrypoint="/repo/scripts/build.sh"
if [ -n "${CI:-}" ]; then
    _entrypoint="/repo/.github/scripts/build.sh"
fi

# forward relevant envs when set
_extra_env=()
[ -n "${_prepare_only:-}" ] && _extra_env+=(-e "_prepare_only")
[ -n "${_gha_final:-}" ] && _extra_env+=(-e _gha_final)
[ -n "${_runner_environment:-}" ] && _extra_env+=(-e _runner_environment)
[ -n "${GITHUB_OUTPUT:-}" ] && _extra_env+=(-e GITHUB_OUTPUT)
[ -n "${ARCH:-}" ] && _extra_env+=(-e ARCH)
[ -n "${SISO_REAPI_ADDRESS:-}" ] && _extra_env+=(-e SISO_REAPI_ADDRESS)
[ -n "${SISO_REAPI_INSTANCE:-}" ] && _extra_env+=(-e SISO_REAPI_INSTANCE)
[ -n "${SISO_LIMITS:-}" ] && _extra_env+=(-e SISO_LIMITS)
[ -n "${HELIUM_PGO_INSTRUMENT:-}" ] && _extra_env+=(-e HELIUM_PGO_INSTRUMENT)

# the client certificate for remote execution is a file on the host
_rbe_mounts=()
for rbe_env_name in $(env | grep ^RBE_ | cut -d= -f1); do
    _extra_env+=(-e "$rbe_env_name")
done
for rbe_file in "${RBE_tls_client_auth_cert:-}" "${RBE_tls_client_auth_key:-}"; do
    [ -n "$rbe_file" ] && _rbe_mounts+=(-v "$rbe_file:$rbe_file:ro")
done

for sccache_env_name in $(env | grep ^SCCACHE_ | cut -d= -f1); do
    _extra_env+=(-e "$sccache_env_name")
done

for actions_env_name in $(env | grep ^ACTIONS_ | cut -d= -f1); do
    _extra_env+=(-e "$actions_env_name")
done

_build_start=$(date)
echo "docker build start at ${_build_start}"

_gha_mount=()

if [ -n "${GITHUB_OUTPUT:-}" ]; then
    _gha_mount=(-v "$GITHUB_OUTPUT:$GITHUB_OUTPUT")
fi

cd "${_base_dir}" && docker run --rm -i \
    -u "${_user_uidgid}" \
    -v "${_base_dir}:/repo" \
    "${_gha_mount[@]}" \
    "${_rbe_mounts[@]}" \
    "${_extra_env[@]}" "${_image}" bash "${_entrypoint}" "$@"

_build_end=$(date)
echo -e "docker build start at ${_build_start}, end at ${_build_end}"

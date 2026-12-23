#!/bin/bash
if [ "$2" == "debug" ] ; then
  readonly DEBUG=true
else
  readonly DEBUG=fale
fi

debug() {
  if [ "$DEBUG" == "true" ] ; then
    echo "DEBUG: $1"
  fi
}

quote_arg() {
  printf '%q' "$1"
}

# Check if a container ID or name was provided
if [ -z "$1" ]; then
  echo "Usage: $0 <container_name_or_id>"
  exit 1
fi

# Get container details using docker inspect
container_id=$1
container_info=$(docker inspect "$container_id")

# Initialize an empty array for the docker command
docker_command=()

#echo" container name..."
# Extract the container name
container_name=$(echo "$container_info" | jq -r '.[0].Name // empty' | sed 's/\///')

debug "image name..."
# Extract the image name
image=$(echo "$container_info" | jq -r '.[0].Config.Image // empty')
if [ -z "$image" ]; then
  echo "Error: Image not found for container $container_id."
  exit 1
fi


# The image's own settings, so values the container only inherits from it can be left out. If the image is gone,
# everything is shown instead.
image_id=$(echo "$container_info" | jq -r '.[0].Image // empty')
image_config=$(docker image inspect "$image_id" 2>/dev/null | jq -c '.[0].Config // {}' 2>/dev/null)
[ -n "$image_config" ] || image_config='{}'

# Adds a flag for every string a jq filter returns. '$c' is the container and '$i' its image's settings.
add_flags() {
  local flag=$1 filter=$2 value
  while IFS= read -r -d '' value; do
    docker_command+=("$flag $(quote_arg "$value")")
  done < <(jq -j --argjson i "$image_config" ".[0] as \$c | ($filter) | . + \"\\u0000\"" <<< "$container_info")
}

# Add base docker command to the array
docker_command+=("docker run -d \\")

# Add name only if it exists
if [ -n "$container_name" ]; then
  docker_command+=("--name $(quote_arg "$container_name")")
fi

debug "network mode..."
# Keep host, none, container:<id>, and user-defined networks; bridge is the default.
network_mode=$(echo "$container_info" | jq -r '.[0].HostConfig.NetworkMode // empty')
case "$network_mode" in
  ""|default|bridge) ;;
  *) docker_command+=("--network $(quote_arg "$network_mode")") ;;
esac

debug "restart policy and privileges..."
add_flags --restart '$c.HostConfig.RestartPolicy // {} | select((.Name // "") != "" and .Name != "no")
  | .Name + (if .Name == "on-failure" and (.MaximumRetryCount // 0) > 0 then ":\(.MaximumRetryCount)" else "" end)'
if [ "$(echo "$container_info" | jq -r '.[0].HostConfig.Privileged // false')" = 'true' ]; then
  docker_command+=("--privileged")
fi
add_flags --cap-add '$c.HostConfig.CapAdd // [] | .[]'
add_flags --cap-drop '$c.HostConfig.CapDrop // [] | .[]'
add_flags --device '$c.HostConfig.Devices // [] | .[] | "\(.PathOnHost):\(.PathInContainer):\(.CgroupPermissions // "rwm")"'

debug "environment variables (not from the image)..."
add_flags -e '($c.Config.Env // []) - ($i.Env // []) | .[]'

debug "port mappings..."
# Extract port mappings and add each port to the array individually
while IFS= read -r -d '' port; do
  docker_command+=("-p $(quote_arg "$port")")
done < <(jq -j '
  (.[0].HostConfig.PortBindings // {}) | to_entries[]? |
  .key as $container_port | .value[]? |
  select((.HostPort // "") != "") |
  ((if (.HostIp // "") == "" then ""
    elif (.HostIp | contains(":")) then "[" + .HostIp + "]:"
    else .HostIp + ":" end) + .HostPort + ":" + $container_port + "\u0000")
' <<< "$container_info")

debug "volumes..."
# Volumes are mounted by name: with the path of their data instead, Docker would see them as unused, and pruning
# volumes could delete them.
add_flags -v '$c.Mounts // [] | .[] | select((.Type // "bind") | . == "bind" or . == "volume")
  | (if (.Name // "") != "" then .Name else .Source end) + ":" + .Destination + (if .RW == false then ":ro" else "" end)'
add_flags --tmpfs '($c.HostConfig.Tmpfs // {} | to_entries[] | .key + (if (.value // "") != "" then ":" + .value else "" end)),
  ($c.HostConfig.Mounts // [] | .[] | select(.Type == "tmpfs")
  | .Target + (if (.TmpfsOptions.SizeBytes // 0) > 0 then ":size=\(.TmpfsOptions.SizeBytes)" else "" end))'

debug "entrypoint..."
# '--entrypoint' takes only the program; the rest of a custom entrypoint goes in front of the command. Setting it also
# clears the image's default command, which is fine because the container's command is always shown.
entrypoint_filter='($c.Config.Entrypoint // []) as $e | select($e != ($i.Entrypoint // []))'
add_flags --entrypoint "$entrypoint_filter"' | $e[0] // ""'

debug "cmd..."
# Add the image and command
docker_command+=("--log-driver local")
docker_line="-it $(quote_arg "$image")"
# Keep each inspected argument intact, even if it contains whitespace.
while IFS= read -r -d '' arg; do
  docker_line+=" $(quote_arg "$arg")"
done < <(jq -j --argjson i "$image_config" '.[0] as $c | (('"$entrypoint_filter"' | $e[1:][]), ($c.Config.Cmd // [])[])
  | . + "\u0000"' <<< "$container_info")
docker_command+=("$docker_line")

# Output the final docker command with a backslash at the end of each line except the last
echo "${docker_command[0]}"
for ((i = 1; i < ${#docker_command[@]}; i++)); do
  if [ $i -lt $((${#docker_command[@]} - 1)) ]; then
    echo "    ${docker_command[$i]} \\"
  else
    echo "    ${docker_command[$i]}"
  fi
done

# Name the other common settings this container has, so they aren't lost without notice.
not_included=$(jq -r --argjson i "$image_config" '.[0] | .Config as $c | (.HostConfig // {}) as $h | . as $all
  | ($h.NetworkMode // "") as $net
  | [
      (select(($c.User // "") != ($i.User // "")) | "--user"),
      (select(($c.WorkingDir // "") != ($i.WorkingDir // "")) | "--workdir"),
      (select(($c.Hostname // "") != "" and $c.Hostname != (($all.Id // "")[0:12])
        and $net != "host" and ($net | startswith("container:") | not)) | "--hostname"),
      (select((($c.Labels // {} | to_entries) - ($i.Labels // {} | to_entries)) != []) | "--label"),
      (select(($c.Healthcheck // null) != ($i.Healthcheck // null)) | "health check"),
      (select(($h.Memory // 0) > 0) | "--memory"),
      (select(($h.NanoCpus // 0) > 0 or ($h.CpuQuota // 0) > 0) | "--cpus"),
      (select(($h.CpuShares // 0) > 0) | "--cpu-shares"),
      (select(($h.ShmSize // 67108864) != 67108864) | "--shm-size"),
      (select(($h.ExtraHosts // []) != []) | "--add-host"),
      (select(($h.Dns // []) != []) | "--dns"),
      (select(($h.GroupAdd // []) != []) | "--group-add"),
      (select(($h.Ulimits // []) != []) | "--ulimit"),
      (select(($h.Sysctls // {}) != {}) | "--sysctl"),
      (select(($h.DeviceRequests // []) != []) | "--gpus"),
      (select(($h.Runtime // "runc") | . != "" and . != "runc") | "--runtime"),
      (select(($h.SecurityOpt // []) != [] and $h.Privileged != true) | "--security-opt"),
      (select($h.ReadonlyRootfs == true) | "--read-only"),
      (select($h.Init == true) | "--init"),
      (select($h.AutoRemove == true) | "--rm"),
      (select($h.PublishAllPorts == true) | "--publish-all"),
      (select(($h.PidMode // "") != "") | "--pid"),
      (select(($h.IpcMode // "") | . == "host" or startswith("container:")) | "--ipc"),
      (select(($h.Links // []) != []) | "--link"),
      (select([$all.NetworkSettings.Networks // {} | .[] | .IPAMConfig // {} | .IPv4Address // .IPv6Address // empty] != [])
        | "--ip"),
      (select(($all.NetworkSettings.Networks // {} | length) > 1) | "extra networks"),
      (select([$h.Mounts // [] | .[] | .VolumeOptions.Subpath // empty] != []) | "volume subpaths"),
      (select([$all.Mounts // [] | .[] | .Type // "bind" | select(. != "bind" and . != "volume" and . != "tmpfs")] != [])
        | "image mounts")
    ] | join(", ")' <<< "$container_info")
if [ -n "$not_included" ]; then
  echo "# This container also uses settings that are not in the command above: $not_included"
  echo "# Check them with: docker inspect $(quote_arg "${container_name:-$container_id}")"
fi

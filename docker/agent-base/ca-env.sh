# shellcheck shell=sh
# Optional corporate CA for nix, git, node and the JVM. Sourced by the
# entrypoint and by the shell rc files: shells from `docker exec` (e.g. VS Code
# devcontainer terminals) do not run the entrypoint.
_agent_ca="${AGENT_CA_FILE:-/run/secrets/ca}"
if [ -r "$_agent_ca" ]; then
  _agent_tmp="${TMPDIR:-/tmp}"
  _agent_bundle="$_agent_tmp/agent-base-ca-bundle.$(id -u).crt"
  if [ ! -f "$_agent_bundle" ]; then
    cat /nix/var/nix/profiles/default/etc/ssl/certs/ca-bundle.crt "$_agent_ca" >"$_agent_bundle.$$"
    mv -f "$_agent_bundle.$$" "$_agent_bundle"
  fi
  export NIX_SSL_CERT_FILE="$_agent_bundle" SSL_CERT_FILE="$_agent_bundle" \
    GIT_SSL_CAINFO="$_agent_bundle" NODE_EXTRA_CA_CERTS="$_agent_ca"

  # Java truststore: the JDK cacerts plus the CA (gradle, maven)
  _agent_keytool="${JAVA_HOME:+$JAVA_HOME/bin/keytool}"
  [ -x "${_agent_keytool:-}" ] || _agent_keytool="$(command -v keytool || true)"
  if [ -n "$_agent_keytool" ]; then
    _agent_truststore="$_agent_tmp/agent-base-truststore.$(id -u).jks"
    if [ ! -f "$_agent_truststore" ]; then
      _agent_java_home="${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$_agent_keytool")")")}"
      cp "$_agent_java_home/lib/security/cacerts" "$_agent_truststore.$$"
      chmod u+w "$_agent_truststore.$$"
      "$_agent_keytool" -importcert -noprompt -storepass changeit -alias agent-ca \
        -file "$_agent_ca" -keystore "$_agent_truststore.$$" >/dev/null
      mv -f "$_agent_truststore.$$" "$_agent_truststore"
    fi
    export JAVAX_NET_SSL_TRUSTSTORE="$_agent_truststore"
    case " ${JAVA_TOOL_OPTIONS:-} " in
      *" -Djavax.net.ssl.trustStore=$_agent_truststore "*) ;;
      *) export JAVA_TOOL_OPTIONS="${JAVA_TOOL_OPTIONS:+$JAVA_TOOL_OPTIONS }-Djavax.net.ssl.trustStore=$_agent_truststore" ;;
    esac
  fi
fi
unset _agent_ca _agent_tmp _agent_bundle _agent_keytool _agent_truststore _agent_java_home

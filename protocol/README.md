# HomeNet v1

QR / paste is UTF-8 JSON with v=1, host (ASCII DNS name or unbracketed IP), port (TCP), pin (lowercase SHA256 of DER leaf certificate), token (32 random bytes, raw URL-safe Base64). Treat QR like a password. Verify its origin in person.

POST /v1/enroll over pinned TLS accepts JSON {token,name,key}. key is a base64-encoded public WireGuard key. Success returns a JSON object with string fields name, address (comma-separated interface CIDRs), dns (IPv4), serverKey (public), endpoint (host:port) and a routes array of CIDRs. No private client key leaves the OS adapter. GET /health returns 204. No redirects.

Native bridge operations use maps with op and id (32 lowercase hex digits). create returns key, delete forgets that key, start accepts config (wg-quick without PrivateKey), stop removes the tunnel, status returns up (interface state), rx and tx (cumulative bytes), handshake (Unix seconds when available). Mobile uses channel net.homenetbridge/v1, Windows uses one JSON request on stdin and response on stdout per process. Only one tunnel is active.

POST /wireguard is a bearer-authenticated loopback-only registration endpoint for the Windows wizard. Its request body is a 44-byte Base64 public key and its response contains Address, DNS, ServerKey and Endpoint. The launcher shows a complete WireGuard profile locally. This is separate from HomeNet invitation JSON and must be treated as a long-lived secret.

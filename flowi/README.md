# FLOWI TEST 1.1 – zentraler KI-PC

Only for https://trummcardsgit.github.io/rhtflow-test/. Pilot with synthetic test messages, no automatic access to customer data. No direct Ollama exposure.

## Central server (Windows)
- Keep Ollama bound to 127.0.0.1:11434 on this PC and install qwen3.5:2b. Disable cloud features.
- Reserve a fixed private IPv4 address for the server and configure internal DNS for flowi.rhtflow.test pointing to it. This name is reserved for testing; use an internal DNS/hosts entry. Do not publish the server to the Internet or forward its port.
- Obtain a trusted server certificate with DNS SAN flowi.rhtflow.test from company IT/PKI; export the certificate chain and its private key as PEM. Store the key only on the server, with restricted filesystem permissions. Clients must trust the certificate issuer via managed OS/browser trust. Never disable certificate validation.
- Permit incoming TCP 11435 in the Windows firewall only from approved private LAN/VPN subnets and on the correct network profile. Use the actual IP/subnet, not the example.
- Download connector.py on the server only. Example (replace IP/subnet and certificate paths with approved values):

  py -3 connector.py --lan-ip 192.168.20.5 --allow-network 192.168.20.0/24 --cert server-chain.pem --key server-key.pem --clients 3

- Every startup issues distinct random codes for the selected number of test users. Distribute each privately; a server restart invalidates all codes. Never paste them into GitHub, chats or logs.
- On a client on LAN/VPN, open RHTFLOW TEST, select Firmenserver in FLOWI, enter the assigned code, and approve Local Network Access if prompted. No Python or Ollama needed on clients.
- The prototype processes only one generation at a time; concurrent requests receive HTTP 429 and the UI invites retry. No chat or code persistence. RHTFLOW sign-in and connector pairing are separate; automatic SSO and independent revocation are not yet provided. GitHub Pages shares a browser origin with other repositories of the same owner; codes are still required.
- To stop press Ctrl+C. To use the original loopback mode on one PC, run py -3 connector.py with no parameters and select Dieser PC.
- The Python HTTP server is for a limited TEST pilot, not production deployment. Production needs stronger operational controls, account-bound authentication, revocation, capacity testing and security review.

sequenceDiagram
    autonumber
    actor User as 📱 Your Phone / Browser
    participant ISP as 🏢 Local WiFi / Mobile Carrier
    participant CF as ☁️ Cloudflare Edge Network (Port 443)
    participant VPS as 🖥️ Your Linux VPS (Hidden)
    participant Claude as 🤖 Anthropic Claude (claude.ai)

    Note over User,ISP: Step A: Local Network Inspection
    User->>ISP: 1. TLS 1.3 Request to Cloudflare (Port 443)
    Note over ISP: 🔍 Local Firewall sees ONLY:<br/>• Destination: 104.16.x.x (Cloudflare)<br/>• Port: 443 (Standard HTTPS)<br/>• SNI: *.trycloudflare.com<br/>❌ NO mention of "claude.ai" or your VPS!

    ISP->>CF: 2. Delivers packet to Cloudflare Edge
    CF->>VPS: 3. Cloudflare Tunnel forwards encrypted stream to VPS
    
    Note over VPS,Claude: Step B: Request Execution
    VPS->>Claude: 4. VPS connects to claude.ai using VPS Public IP
    Note over Claude: 🤖 Claude.ai sees:<br/>• Visitor IP = YOUR VPS IP<br/>(e.g., US / UK / Germany VPS location)

    Claude-->>VPS: 5. Claude sends AI response / token stream to VPS
    VPS-->>CF: 6. VPS pushes response through Cloudflare Tunnel
    CF-->>ISP: 7. Encrypted HTTPS packet sent back to Mobile
    ISP-->>User: 8. Claude web page / AI answer appears on your screen!

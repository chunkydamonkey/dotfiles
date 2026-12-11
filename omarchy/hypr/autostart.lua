-- Extra autostart processes.
-- o.launch_on_start("my-service")

-- Tailscale's tray icon (the daemon itself runs as a system service).
o.launch_on_start("tailscale systray")

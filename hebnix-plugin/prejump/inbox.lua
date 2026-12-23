-- Where the browser extension leaves launch requests.
-- install.ps1 rewrites this if your Downloads folder is somewhere else.
return (os.getenv("USERPROFILE") or "") .. "/Downloads/HebnixPrejump/launch.json"

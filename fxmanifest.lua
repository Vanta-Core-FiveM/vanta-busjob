fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-busjob'
author 'Vanta Core'
description 'The bus job for Vanta Core: a server-checked bus route, forked from qb-busjob'
version '2.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-busjob'

-- Lets resources that depend on qb-busjob run with this one instead.
provide 'qb-busjob'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'locales/*.lua',
    'config.lua',
}

-- No PolyZone or qb-menu needed: lib/zones.lua does the box checks and the menu is in the page.
client_scripts {
    'lib/client.lua',
    'lib/zones.lua',
    'client/main.lua',
}

server_script 'server/main.lua'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/vanta.css',
    'html/bus.css',
    'html/app.js',
}

dependency 'vanta-core'

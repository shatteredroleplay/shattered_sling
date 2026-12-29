fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'shattered_sling'
author 'Edvin'
description 'Weapon slings and hand carried rifles for ox_inventory'
version '1.0.0'

dependency 'ox_inventory'

shared_scripts {
    'shared/main.lua',
    'shared/sling.lua',
    'shared/pullouts.lua',
    'shared/weapons.lua',
}

client_scripts {
    'client/inventory.lua',
    'client/sling.lua',
    'client/weapons.lua',
    'client/main.lua',
}

files {
    'stream/sw_sling.ytyp',
}

data_file 'DLC_ITYP_REQUEST' 'stream/sw_sling.ytyp'

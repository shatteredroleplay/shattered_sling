Config.pullouts = {
    ['back'] = {
        dict = 'sw_sling@weapon', clip = 'back_draw', time = 1200, draw = 333, ready = 1050,
        moving = { clip = 'back_draw_move', time = 700, draw = 650, places = { back = { { at = 333, place = 'right' } } } },
        holster = { clip = 'back_holster', time = 1200, stow = 833, moving = { clip = 'back_holster_move', time = 1100 } },
    },
    ['hand'] = {
        dict = 'sw_sling@weapon', clip = 'hand_take', time = 733, draw = 500, ready = 600,
        moving = { clip = 'hand_take_move', time = 733 },
        holster = { clip = 'hand_lower', time = 800, stow = 0, settle = 700, blend = 8.0, moving = { clip = 'hand_lower_move', time = 800 } },
        carry = { idle = 'hand_carry', walk = 'hand_carry_walk', run = 'hand_carry_run', crouch = 'hand_carry_crouch' },
    },
    ['swap'] = {
        dict = 'sw_sling@weapon', clip = 'back_swap', time = 1200, draw = 333, ready = 1050,
        moving = { clip = 'back_swap_move', time = 1200 },
        places = {
            hand = { { at = 0, place = 'rest' }, { at = 333, place = 'right' } },
            back = { { at = 0, place = 'left' }, { at = 1067, place = 'swing' } },
        },
        swing = { time = 133, pos = vec3(0.0982, -0.2214, -0.1504), rot = vec3(18.3, 152.14, -1.2) },
    },
    ['switch'] = {
        dict = 'sw_sling@weapon', clip = 'back_switch', time = 1267, draw = 400, ready = 1117, blend = 8.0,
        moving = { clip = 'back_switch_move', time = 1267 },
        places = {
            hand = { { at = 0, place = 'rest' }, { at = 400, place = 'right' } },
            back = { { at = 0, place = 'left' }, { at = 1133, place = 'swing' } },
        },
        swing = { time = 133, pos = vec3(0.0104, -0.1543, -0.1924), rot = vec3(13.31, 160.16, -7.01) },
    },
    ['front'] = { dict = 'sw_sling@weapon', clip = 'front_draw', time = 900, draw = 400, ready = 750, holster = { clip = 'front_holster', time = 933, stow = 500 } },
    ['sidearm'] = {
        dict = 'sw_sling@weapon', clip = 'side_draw', time = 900, draw = 400, ready = 750, blend = 3.0, fade = 1.0, flag = 32,
        moving = { clip = 'side_draw_walk', time = 900 },
        running = { clip = 'side_draw_run', time = 900 },
        holster = {
            clip = 'side_holster', time = 933, stow = 500, settle = 400, blend = 3.0, fade = 1.0, flag = 32,
            moving = { clip = 'side_holster_walk', time = 933 },
            running = { clip = 'side_holster_run', time = 933 },
        },
    },
}

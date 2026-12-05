" Clipboard config for Wayland sessions.

" OSC52 (vim-oscyank) already covers yanking to the system clipboard,
" so the wl-clipboard provider and unnamedplus are disabled by default.
" Uncomment to use wl-clipboard explicitly instead.

" let g:clipboard = {
"   \ 'name': 'wl-clipboard',
"   \ 'copy':  {'+': ['wl-copy'], '*': ['wl-copy', '--primary']},
"   \ 'paste': {'+': ['wl-paste', '--no-newline'], '*': ['wl-paste', '--no-newline', '--primary']},
"   \ 'cache_enabled': 0,
"   \ }

" set clipboard=unnamedplus

" Clipboard config for X11 sessions.

" xclip: explicit clipboard provider to bypass Alacritty's broken XCB
" clipboard on i686 cross-compiled dev build. Must be defined before set
" clipboard=unnamedplus.
let g:clipboard = {
  \ 'name': 'xclip',
  \ 'copy':  {'+': ['xclip', '-selection', 'clipboard'], '*': ['xclip', '-selection', 'primary']},
  \ 'paste': {'+': ['xclip', '-selection', 'clipboard', '-o'], '*': ['xclip', '-selection', 'primary', '-o']},
  \ 'cache_enabled': 0,
  \ }

set clipboard=unnamedplus

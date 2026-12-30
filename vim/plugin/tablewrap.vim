" tablewrap.vim - reflow plaintext tables within 'textwidth' as you type.
" Needs Vim 8.2+.
" Lives next to vimrc in this repo and is sourced from there; the
" g:loaded_tablewrap guard also makes it safe to drop straight into
" ~/.vim/plugin/ instead.
"
" Format:   Name    | Notes          <- header
"          ---------|---------       <- rule (required)
"           foo     | bar            <- row
"          ---------|---------       <- rule after every row
" A body with no rules yet is read as one row per line.
" A '\' just before a '|' (or at end of line) means a word was split.
" In a table: <Tab> next cell, <CR> same column in the next row.
" :TableWrap reflows the table under the cursor.

if exists('g:loaded_tablewrap') | finish | endif
let g:loaded_tablewrap = 1

function! s:IsRule(s) abort
  return a:s =~# '^[-|]*-[-|]*$' && stridx(a:s, '|') >= 0
endfunction

function! s:Split(s) abort
  " A '|' always separates columns; a '\' before it is the split marker.
  return split(a:s, '|', 1)
endfunction

function! s:Width(s) abort
  return strdisplaywidth(a:s)
endfunction

" Table around line lnum: [first, last, ncols], or [] if not a table.
function! s:Find(lnum) abort
  if stridx(getline(a:lnum), '|') < 0 | return [] | endif
  let first = a:lnum
  while first > 1 && stridx(getline(first - 1), '|') >= 0 | let first -= 1 | endwhile
  let last = a:lnum
  while last < line('$') && stridx(getline(last + 1), '|') >= 0 | let last += 1 | endwhile
  let n = 0
  for l in range(first + 1, last)
    if s:IsRule(getline(l))
      let n = len(s:Split(getline(l)))
      break
    endif
  endfor
  if n < 2 | return [] | endif
  for l in range(first, last)
    if len(s:Split(getline(l))) != n | return [] | endif
  endfor
  return [first, last, n]
endfunction

" One physical field -> [text, split_marker, chars_stripped_from_left]
function! s:Piece(field, col, isfirst, keep) abort
  let f = a:field
  let lead = 0
  if a:col > 0 || f =~# '^ '
    if f =~# '^ ' | let f = strcharpart(f, 1) | let lead = 1 | endif
  endif
  if a:isfirst
    let m = strchars(matchstr(f, '^ *'))
    if a:keep >= 0 | let m = min([m, max([a:keep - lead, 0])]) | endif
    let f = strcharpart(f, m)
    let lead += m
  endif
  let marker = f =~# '\\ *$'
  if marker
    let f = substitute(f, '\\ *$', '', '')
  else
    " In the cursor cell, keep the spaces typed before the cursor.
    let t = substitute(f, ' *$', '', '')
    if a:keep >= 0
      let t = strcharpart(f, 0, max([strchars(t), a:keep - lead]))
    endif
    let f = t
  endif
  return [f, marker, lead]
endfunction

" Parse into rows; rows[r][c] is the cell's unwrapped text.
" cur is filled with the logical cursor position {r, c, off}.
function! s:Parse(first, last, n, curline, curcol, cur) abort
  let groups = []
  let grp = []
  let ruled = 0
  let seen_rule = 0
  for l in range(a:first, a:last)
    if s:IsRule(getline(l))
      if seen_rule && !empty(grp) | let ruled = 1 | endif
      let seen_rule = 1
      if !empty(grp) | call add(groups, grp) | let grp = [] | endif
    else
      call add(grp, l)
    endif
  endfor
  if !empty(grp) | call add(groups, grp) | endif

  " No rule after any body line yet: every body line is its own row.
  if !ruled && len(groups) > 1
    let groups = [groups[0]] + map(copy(groups[1]), '[v:val]')
  endif

  let rows = []
  for g in groups
    let row = []
    for c in range(a:n)
      let pieces = []
      let cur_i = -1
      let cur_off = 0
      for i in range(len(g))
        let raw = s:Split(getline(g[i]))[c]
        let keep = -1
        if g[i] == a:curline
          let before = strpart(getline(g[i]), 0, a:curcol - 1)
          let parts = s:Split(before)
          if (empty(before) ? 0 : len(parts) - 1) == c
            let keep = strchars(empty(before) ? '' : parts[-1])
            let cur_i = i
          endif
        endif
        let p = s:Piece(raw, c, i == 0, keep)
        if keep >= 0 | let cur_off = max([keep - p[2], 0]) | endif
        call add(pieces, p)
      endfor

      " Drop trailing blank lines, but never the cursor's line.
      let end = len(pieces) - 1
      while end > max([cur_i, 0]) && pieces[end][0] ==# '' | let end -= 1 | endwhile

      let text = ''
      let started = 0
      for i in range(0, end)
        if i > 0 && started && !pieces[i - 1][1] | let text .= ' ' | endif
        if i == cur_i
          let a:cur.r = len(rows)
          let a:cur.c = c
          let a:cur.off = strchars(text) + min([cur_off, strchars(pieces[i][0])])
        endif
        let text .= pieces[i][0]
        let started = started || pieces[i][0] !=# ''
      endfor
      call add(row, text)
    endfor
    call add(rows, row)
  endfor
  return rows
endfunction

function! s:LongestWord(s) abort
  return max([1] + map(split(a:s), 's:Width(v:val)'))
endfunction

" Grow the narrowest unsatisfied column until the budget is used up.
function! s:Grow(widths, limits, budget) abort
  let left = a:budget
  for w in a:widths | let left -= w | endfor
  while left > 0
    let best = -1
    for c in range(len(a:widths))
      if a:widths[c] < a:limits[c] && (best < 0 || a:widths[c] < a:widths[best])
        let best = c
      endif
    endfor
    if best < 0 | break | endif
    let a:widths[best] += 1
    let left -= 1
  endwhile
  return a:widths
endfunction

function! s:Allocate(rows, n) abort
  let floor = get(g:, 'tablewrap_min_width', 3)
  let nat = repeat([floor], a:n)
  let word = repeat([1], a:n)
  for row in a:rows
    for c in range(a:n)
      let nat[c] = max([nat[c], s:Width(row[c])])
      let word[c] = max([word[c], s:LongestWord(row[c])])
    endfor
  endfor
  if &textwidth <= 0 | return nat | endif
  let budget = max([&textwidth - (3 * a:n - 1), a:n])
  let total = 0
  for w in nat | let total += w | endfor
  if total <= budget | return nat | endif
  let base = map(range(a:n), 'min([nat[v:val], max([floor, word[v:val]])])')
  let total = 0
  for w in base | let total += w | endfor
  if total > budget
    " Words have to be split: share the space fairly.
    return s:Grow(repeat([1], a:n), base, budget)
  endif
  return s:Grow(base, nat, budget)
endfunction

" Wrap to width w. Returns [[start_offset, text, split_marker], ...]
function! s:Wrap(s, w) abort
  let out = []
  let start = 0
  let len = strchars(a:s)
  while 1
    let fit = 0
    while start + fit < len && s:Width(strcharpart(a:s, start, fit + 1)) <= a:w
      let fit += 1
    endwhile
    if start + fit >= len
      call add(out, [start, strcharpart(a:s, start), 0])
      return out
    endif
    let fit = max([fit, 1])
    " Last space that can end this line.
    let brk = fit
    while brk > 0 && strcharpart(a:s, start + brk, 1) !=# ' ' | let brk -= 1 | endwhile
    if brk > 0
      call add(out, [start, strcharpart(a:s, start, brk), 0])
      let start += brk + 1
    else
      call add(out, [start, strcharpart(a:s, start, fit), 1])
      let start += fit
    endif
  endwhile
endfunction

function! s:Line(cells, widths, marks) abort
  let parts = []
  for c in range(len(a:widths))
    let pad = repeat(' ', max([a:widths[c] - s:Width(a:cells[c]), 0]))
    call add(parts, ' ' . a:cells[c] . pad . (a:marks[c] ? '\' : ' '))
  endfor
  " The marker sits right after the text column, so it parses unambiguously.
  return join(parts, '|')
endfunction

function! s:Reflow() abort
  let t = s:Find(line('.'))
  if empty(t) || s:IsRule(getline('.')) | return | endif
  let [first, last, n] = t
  let cur = {}
  let rows = s:Parse(first, last, n, line('.'), col('.'), cur)
  if empty(rows) | return | endif
  let widths = s:Allocate(rows, n)
  let rule = join(map(copy(widths), 'repeat("-", v:val + 2)'), '|')

  let out = []
  let target = []
  for r in range(len(rows))
    let wrapped = map(range(n), 's:Wrap(rows[r][v:val], widths[v:val])')
    let height = max(map(copy(wrapped), 'len(v:val)'))
    for i in range(height)
      let cells = map(range(n), 'i < len(wrapped[v:val]) ? wrapped[v:val][i][1] : ""')
      let marks = map(range(n), 'i < len(wrapped[v:val]) ? wrapped[v:val][i][2] : 0')
      call add(out, s:Line(cells, widths, marks))
      if !empty(cur) && cur.r == r && i < len(wrapped[cur.c])
            \ && wrapped[cur.c][i][0] <= cur.off
        let in = min([cur.off - wrapped[cur.c][i][0], widths[cur.c]])
        let text = strcharpart(cells[cur.c], 0, in)
        let text .= repeat(' ', in - strchars(text))
        let prefix = matchstr(out[-1], '^\%([^|]*|\)\{' . cur.c . '}')
        let target = [first + len(out) - 1, strlen(prefix) + 1 + strlen(text) + 1]
      endif
    endfor
    call add(out, rule)
  endfor

  if out !=# getline(first, last)
    let old = last - first + 1
    if len(out) > old
      call append(last, repeat([''], len(out) - old))
    elseif len(out) < old
      silent call deletebufline('%', first + len(out), last)
    endif
    call setline(first, out)
  endif
  if !empty(target) | call cursor(target[0], target[1]) | endif
endfunction

" Stop Vim's own textwidth wrapping from breaking table lines.
function! s:Guard() abort
  let inside = !empty(s:Find(line('.')))
  if inside && !exists('b:tablewrap_fo')
    let b:tablewrap_fo = &l:formatoptions
    setlocal formatoptions-=t formatoptions-=c formatoptions-=a
  elseif !inside && exists('b:tablewrap_fo')
    let &l:formatoptions = b:tablewrap_fo
    unlet b:tablewrap_fo
  endif
endfunction

function! s:CellStart(lnum, c) abort
  let prefix = matchstr(getline(a:lnum), '^\%([^|]*|\)\{' . a:c . '}')
  return strlen(prefix) + 2
endfunction

function! s:CellEnd(lnum, c) abort
  let cell = s:Split(getline(a:lnum))[a:c]
  let start = s:CellStart(a:lnum, a:c)
  return start + strlen(substitute(strpart(cell, 1), ' *$', '', ''))
endfunction

function! s:Column() abort
  return len(s:Split(strpart(getline('.'), 0, col('.') - 1) . 'x')) - 1
endfunction

" newrow = 0: next cell.  newrow = 1: same column, next row.
function! s:Jump(newrow) abort
  call s:Reflow()
  let t = s:Find(line('.'))
  if empty(t) | return | endif
  let [first, last, n] = t
  let c = s:Column()
  let l = line('.')
  if !a:newrow && c < n - 1
    let c += 1
    while l > first && !s:IsRule(getline(l - 1)) | let l -= 1 | endwhile
  else
    if !a:newrow | let c = 0 | endif
    while l <= last && !s:IsRule(getline(l)) | let l += 1 | endwhile
    if l >= last
      let rule = getline(l)
      let blank = substitute(rule, '-', ' ', 'g')
      call append(l, [blank, rule])
    endif
    let l += 1
  endif
  call cursor(l, s:CellEnd(l, c))
endfunction

function! s:Key(newrow, fallback) abort
  if empty(s:Find(line('.'))) | return a:fallback | endif
  return "\<Cmd>call <SNR>" . s:SID() . "_Jump(" . a:newrow . ")\<CR>"
endfunction

function! s:SID() abort
  return matchstr(expand('<sfile>'), '<SNR>\zs\d\+\ze_SID')
endfunction

inoremap <silent><expr> <Tab> <SID>Key(0, "\t")
inoremap <silent><expr> <CR>  <SID>Key(1, "\r")

command! TableWrap call s:Reflow()

augroup tablewrap
  autocmd!
  autocmd InsertEnter,CursorMovedI * call s:Guard()
  autocmd TextChangedI * call s:Reflow()
augroup END

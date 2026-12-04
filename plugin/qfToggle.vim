vim9script

# Quickfix penceresini toggle et
def ToggleQuickfix()
    var qf_win = getqflist({winid: 0}).winid
    if qf_win > 0
        cclose
    else
        copen
    endif
enddef

# Konum listesi (location list) penceresini toggle et
def ToggleLoclist()
    var l_win = getloclist(0, {winid: 0}).winid
    if l_win > 0
        lclose
        return
    endif
    var owner = win_getid()
    lopen
    if getwinvar(owner, 'orphansd_owner', 0) == 1
        setwinvar(win_getid(), 'orphansd_preview', owner)
    endif
enddef

# Komut ve kisayollar
command! QfToggle ToggleQuickfix()
command! LfToggle ToggleLoclist()
nnoremap <leader>q :QfToggle<CR>
nnoremap <leader>lq :LfToggle<CR>

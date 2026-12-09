vim9script

# vim-notebox: Pandoc atiflari (@key) icin bibfile onizleme ve hedef acma.
#
#   bgx                 normal modda imlecteki atifin file/url hedefini acar
#   :CitationOpen       ayni islem (istege bagli anahtar ile)
#   :CitationPeek       bibfile girdisini popup'ta gosterir
#
# Imlec bir atif uzerinde durunca (varsayilan 600 ms) bibfile girdisi
# kendiliginden popup'ta gorunur.  Hedef sirasi: file -> url -> doi ->
# diger alanlardaki URL.

import autoload 'noteboxcitation.vim'

if !exists('g:notebox_citation_map')
	g:notebox_citation_map = 'bgx'
endif
if !exists('g:notebox_citation_peek_map')
	g:notebox_citation_peek_map = ''
endif
if !exists('g:notebox_citation_popup')
	g:notebox_citation_popup = 1
endif
if !exists('g:notebox_citation_popup_delay')
	g:notebox_citation_popup_delay = 600
endif
if !exists('g:notebox_citation_popup_maxwidth')
	g:notebox_citation_popup_maxwidth = 100
endif
if !exists('g:notebox_citation_popup_maxheight')
	g:notebox_citation_popup_maxheight = 20
endif
if !exists('g:notebox_citation_open_command')
	g:notebox_citation_open_command = ''
endif
if !exists('g:notebox_citation_openfilesetting')
	g:notebox_citation_openfilesetting = 0
endif


command -nargs=? CitationOpen :call noteboxcitation#OpenAtCursor(<q-args>)
command -nargs=? CitationPeek :call noteboxcitation#PeekAtCursor(<q-args>)


nnoremap <silent> <Plug>CitationOpen; :<C-U>CitationOpen<CR>
nnoremap <silent> <Plug>CitationPeek; :<C-U>CitationPeek<CR>


augroup NoteboxCitation
	autocmd!
	autocmd FileType markdown call noteboxcitation#SetupBuffer()
	autocmd BufLeave,WinLeave,InsertEnter * call noteboxcitation#CancelAndClose()
	autocmd BufWritePost *.bib call noteboxcitation#ClosePopup()
	autocmd VimLeavePre * call noteboxcitation#CancelAndClose()
augroup END

vim9script
import autoload 'noteboxinstitution.vim'

# vim-notebox icin getOtherBns.py entegrasyonu (asenkron).
# Bir ulke icin "diger" kurum bilgi notu belgelerini
# (data/gbns) tarar, ulkeye iliskin bolumleri ayirir, kurum bazli
# hub'lara baglar ve ilk hub notunu acar. Islem arka planda calisir.
# g:otherbn_async = 0 ile senkron davranisa donulur.

var cdir = expand('<sfile>:p:h') .. '/scripts'

if !exists('g:otherbn_python')
	g:otherbn_python = cdir .. '/venv/bin/python3'
endif

if !exists('g:otherbn_script')
	g:otherbn_script = cdir .. '/getOtherBns.py'
endif

var spec = {
	key: 'otherbn',
	cmd: 'Otherbn',
	script: 'getOtherBns.py',
	label: 'diğer kurum',
	dir: cdir,
	fetch_map: '<Leader>bn',
	delete_map: '<Leader>bnd',
}

def g:OtherbnFetch(country: string)
	noteboxinstitution.Fetch(spec, country)
enddef


def g:OtherbnDelete(country: string)
	noteboxinstitution.Delete(spec, country)
enddef


command -nargs=? Otherbnfetch call g:OtherbnFetch(<q-args>)
command -nargs=? Otherbndelete call g:OtherbnDelete(<q-args>)

nnoremap <unique> <Plug>Otherbnfetch; :Otherbnfetch<CR>
if !hasmapto('<Plug>Otherbnfetch;')
	execute 'nnoremap <unique> ' .. get(g:, 'otherbn_fetch_map', spec.fetch_map)
		.. ' <Plug>Otherbnfetch;'
endif

nnoremap <unique> <Plug>Otherbndelete; :Otherbndelete<CR>
if !hasmapto('<Plug>Otherbndelete;')
	execute 'nnoremap <unique> ' .. get(g:, 'otherbn_delete_map', spec.delete_map)
		.. ' <Plug>Otherbndelete;'
endif

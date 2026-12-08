vim9script
import autoload 'noteboxinstitution.vim'

# vim-notebox icin getTuysgmNotes.py entegrasyonu (asenkron).
# Bir ulke icin TUYSGM "Bilgi Notu" .doc dosyalarini
# (data/{iso3}/gbn/tuysgm) notlara cevirir, notlari ulke tuysgm hub'ina
# baglar ve o hub notunu acar. Islem arka planda calisir; vim donmaz.
# g:tuysgm_async = 0 ile senkron davranisa donulur.

var cdir = expand('<sfile>:p:h') .. '/scripts'

if !exists('g:tuysgm_python')
	g:tuysgm_python = cdir .. '/venv/bin/python3'
endif

if !exists('g:tuysgm_script')
	g:tuysgm_script = cdir .. '/getTuysgmNotes.py'
endif

var spec = {
	key: 'tuysgm',
	cmd: 'Tuysgm',
	script: 'getTuysgmNotes.py',
	label: 'TÜYSGM',
	dir: cdir,
	fetch_map: '<Leader>ty',
	delete_map: '<Leader>tyd',
}

def g:TuysgmFetch(country: string)
	noteboxinstitution.Fetch(spec, country)
enddef


def g:TuysgmDelete(country: string)
	noteboxinstitution.Delete(spec, country)
enddef


command -nargs=? Tuysgmfetch call g:TuysgmFetch(<q-args>)
command -nargs=? Tuysgmdelete call g:TuysgmDelete(<q-args>)

nnoremap <unique> <Plug>Tuysgmfetch; :Tuysgmfetch<CR>
if !hasmapto('<Plug>Tuysgmfetch;')
	execute 'nnoremap <unique> ' .. get(g:, 'tuysgm_fetch_map', spec.fetch_map)
		.. ' <Plug>Tuysgmfetch;'
endif

nnoremap <unique> <Plug>Tuysgmdelete; :Tuysgmdelete<CR>
if !hasmapto('<Plug>Tuysgmdelete;')
	execute 'nnoremap <unique> ' .. get(g:, 'tuysgm_delete_map', spec.delete_map)
		.. ' <Plug>Tuysgmdelete;'
endif

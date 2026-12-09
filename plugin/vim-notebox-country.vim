vim9script
import autoload 'notebox.vim'

# vim-notebox icin getCountry.py entegrasyonu (asenkron).
# Bir ulke icin tum otomatik sayfalari uretir (dbwn, WB gostergeleri, tek
# tarafli ticaret, ikili ticaret (TUR), harita), ciktilari canli akitir ve
# haritayi ulke hub sayfasinda YAML basliginin hemen altina yerlestirir.
# Islem arka planda calisir; vim donmaz. Bitince ulke hub'i acilir.
# g:country_async = 0 ile eski senkron davranisa donulur.

var cdir = expand('<sfile>:p:h') .. '/scripts'

if !exists('g:country_python')
	g:country_python = cdir .. '/venv/bin/python3'
endif

if !exists('g:country_script')
	g:country_script = cdir .. '/getCountry.py'
endif

if !exists('g:country_map_height')
	g:country_map_height = 350
endif

if !exists('g:tradeapp_dir')
	g:tradeapp_dir = '~/calisma/tmapp'
endif

var s_lines: list<string> = []
var s_partial = ''
var s_logbuf = -1
var s_orig_win = 0
var s_running = false
# Tazelik kontrol fazi ile uretim fazi arasinda tasinan durum.
var s_gates: dict<dict<string>> = {}
var s_name = ''
var s_year = ''
var s_box = ''


# [betik, g:<onek>_report_* ayarlari, --skip-* eki, varsayilan yas, yil alir]
def GateSpecs(): list<list<any>>
	return [
		['getLeaders.py', 'leaders', 'leaders', 30, false],
		['getUlkeTrapor.py', 'country', 'stmd', 7, true],
		['getIkiliRapor.py', 'country', 'tmd', 7, true],
		['getTbupNotes.py', 'tbup', 'tbup', 30, false],
		['getTubitakNotes.py', 'tubitak', 'tubitak', 30, false],
		['getKosgebNotes.py', 'kosgeb', 'kosgeb', 30, false],
		['getTuysgmNotes.py', 'tuysgm', 'tuysgm', 30, false],
		['getOtherBns.py', 'otherbn', 'otherbn', 30, false],
	]
enddef


def LogLine(line: string)
	s_lines->add(line)
	if s_logbuf > 0 && bufexists(s_logbuf)
		appendbufline(s_logbuf, '$', line)
	endif
enddef


def OutCb(_ch: channel, msg: string)
	s_partial = s_partial .. msg
	while true
		var nl = stridx(s_partial, "\n")
		if nl < 0
			break
		endif
		var line = strpart(s_partial, 0, nl)
		s_partial = strpart(s_partial, nl + 1)
		OnLine(line)
	endwhile
enddef


def FlushPartial()
	if s_partial != ''
		var line = s_partial
		s_partial = ''
		OnLine(line)
	endif
enddef


# GATE<TAB>script<TAB>exists<TAB>fresh<TAB>text satirlarini toplar.
# true: satir bir tazelik kaydiydi (günlüğe yazilmaz).
def TakeGateLine(line: string): bool
	if strpart(line, 0, 5) != "GATE\t"
		return false
	endif
	var f = split(line, "\t", true)
	if len(f) >= 5
		s_gates[f[1]] = {exists: f[2], fresh: f[3], text: f[4]}
	endif
	return true
enddef


def OnLine(line: string)
	if TakeGateLine(line)
		return
	endif
	LogLine(line)
	notebox.Step(line)
enddef


def TargetFromOutput(): string
	FlushPartial()
	var target = ''
	for line in s_lines
		if line =~ '^HUB: '
			target = substitute(line, '^HUB: ', '', '')
		endif
	endfor
	if target == ''
		for line in s_lines
			if line =~ '^INDEX: '
				target = substitute(line, '^INDEX: ', '', '')
			endif
		endfor
	endif
	return target
enddef


def CloseLog()
	if s_logbuf > 0 && bufexists(s_logbuf)
		var wi = bufwinid(s_logbuf)
		if wi != -1
			win_execute(wi, 'close')
		endif
	endif
enddef


def FailureSummary(): string
	# getCountry.py'nin ürettiği FAILED:/NODATA: satırlarını okunur özete çevirir.
	var parts: list<string> = []
	for line in s_lines
		if line =~ '^FAILED: '
			parts->add('HATA ' .. substitute(line, '^FAILED: ', '', ''))
		elseif line =~ '^NODATA: '
			parts->add('veri yok ' .. substitute(line, '^NODATA: ', '', ''))
		endif
	endfor
	return join(parts, ' | ')
enddef


def GateExitCb(_j: job, status: number)
	FlushPartial()
	if status != 0
		LogLine('UYARI: tazelik kontrolü tamamlanamadı (kod ' .. status
			.. '); tüm adımlar çalıştırılacak')
	endif
	var skips = SkipFlags()
	job_start(FetchArgs(s_name, s_year, skips),
		{out_cb: OutCb, err_cb: OutCb, exit_cb: ExitCb,
		cwd: s_box, mode: 'raw'})
enddef


def ExitCb(_j: job, status: number)
	s_running = false
	var target = TargetFromOutput()
	if status != 0
		# Günlüğü KAPATMA: hangi adımın düştüğü burada görünür.
		var summary = FailureSummary()
		if summary != ''
			echom notebox.Label('getCountry.py') .. ' — sorunlu adımlar — ' .. summary
		else
			echom notebox.Label('getCountry.py')
				.. ' — adımlardan biri başarısız; ayrıntı [Countryfetch] penceresinde'
		endif
		return
	endif
	if get(g:, 'country_keep_log', 0) == 0
		var target_ok = target != '' && filereadable(target)
		if target_ok
			CloseLog()
		endif
	endif
	if target != '' && filereadable(target)
		if s_orig_win != 0 && win_id2win(s_orig_win) > 0
			win_gotoid(s_orig_win)
		endif
		execute 'edit ' .. fnameescape(target)
		echom notebox.Label('getCountry.py') .. ' — tamamlandı'
	else
		echom notebox.Label('getCountry.py')
			.. ' — bitti ama hedef üretilemedi; günlük penceresine bakın'
	endif
enddef


def GateArgs(name: string, year: string): list<string>
	var args = [expand(g:country_python), expand(g:country_script), name]
	if year != ''
		args->add('--trade-year')
		args->add(year)
	endif
	args->add('--gate-report')
	return args
enddef


def FetchArgs(name: string, year: string, skips: list<string>): list<string>
	var args = [expand(g:country_python), expand(g:country_script), name]
	if year != ''
		args->add('--trade-year')
		args->add(year)
	endif
	args->extend(skips)
	return args
enddef


def ShellJoin(args: list<string>): string
	return join(mapnew(args, (_, a) => shellescape(a)), ' ')
enddef


# 1 = rapor uret, 0 = atla (taze veya kullanici hayir dedi)
def GateDecide(script: string, prefix: string, default_age: number): bool
	if get(g:, prefix .. '_report_check', 1) == 0
		return true
	endif
	var rec = get(s_gates, script, {})
	if empty(rec) || get(rec, 'exists', '') == ''
		return true
	endif
	var text = get(rec, 'text', '')
	var max_age = get(g:, prefix .. '_report_max_age_days', default_age)
	if str2nr(get(rec, 'fresh', '0')) == 1
		echom notebox.Label(script) .. ' atlandı: ' .. text
			.. ' (' .. max_age .. ' günden yeni)'
		return false
	endif
	if get(g:, prefix .. '_report_ask', 1) != 0
		if confirm(notebox.Label(script) .. "\n" .. text
			.. "\nYeni rapor oluşturulsun mu?", "&Evet\n&Hayır", 2) != 1
			echom notebox.Label(script) .. ' atlandı: ' .. text
			return false
		endif
	endif
	return true
enddef


def SkipFlags(): list<string>
	var skips: list<string> = []
	for spec in GateSpecs()
		if !GateDecide(spec[0], spec[1], spec[3])
			skips->add('--skip-' .. spec[2])
		endif
	endfor
	return skips
enddef


def SetEnv(box: string)
	$NOTES_DIR = box
	notebox.ExportSkeleton(box)
	$NOTES_BIB_DIR = notebox.BibDir(box)
	$NOTES_AUTOHUB = get(g:, 'notes_autohub', 1) ? '1' : '0'
	$NOTES_MAP_HEIGHT = string(g:country_map_height)
	$NOTES_REPORT_MAX_AGE_DAYS = string(get(g:, 'country_report_max_age_days', 7))
	$TRADEAPP_DIR = expand(g:tradeapp_dir)
	$NOTES_LEADERS_REPORT_MAX_AGE_DAYS = string(get(g:, 'leaders_report_max_age_days', 30))
	$NOTES_WB_REPORT_MAX_AGE_DAYS = string(get(g:, 'wb_report_max_age_days', 7))
	$NOTES_TBUP_REPORT_MAX_AGE_DAYS = string(get(g:, 'tbup_report_max_age_days', 30))
	$NOTES_TUBITAK_REPORT_MAX_AGE_DAYS = string(get(g:, 'tubitak_report_max_age_days', 30))
	$NOTES_KOSGEB_REPORT_MAX_AGE_DAYS = string(get(g:, 'kosgeb_report_max_age_days', 30))
	$NOTES_TUYSGM_REPORT_MAX_AGE_DAYS = string(get(g:, 'tuysgm_report_max_age_days', 30))
	$NOTES_OTHERBN_REPORT_MAX_AGE_DAYS = string(get(g:, 'otherbn_report_max_age_days', 30))
	# Kontrolu kapatilmis betikler icin --gate-report bosuna --check calistirmasin.
	var off: list<string> = []
	for spec in GateSpecs()
		if get(g:, spec[1] .. '_report_check', 1) == 0
			off->add(spec[0])
		endif
	endfor
	$NOTES_GATE_DISABLED = join(off, ',')
enddef


def SyncRun(box: string, name: string, year: string)
	s_gates = {}
	notebox.Checking('getCountry.py')
	var gate_cmd = 'cd ' .. shellescape(box) .. ' && '
		.. ShellJoin(GateArgs(name, year))
	for line in systemlist(gate_cmd)
		TakeGateLine(line)
	endfor
	var skips = SkipFlags()
	var cmd = 'cd ' .. shellescape(box) .. ' && '
		.. ShellJoin(FetchArgs(name, year, skips))
	notebox.Busy('getCountry.py', name)
	var out = systemlist(cmd)
	for line in out
		notebox.Step(line)
	endfor
	echom join(out, "\n")
	var target = ''
	for line in out
		if line =~ '^HUB: '
			target = substitute(line, '^HUB: ', '', '')
		endif
	endfor
	if target == ''
		for line in out
			if line =~ '^INDEX: '
				target = substitute(line, '^INDEX: ', '', '')
			endif
		endfor
	endif
	checktime
	if target != '' && filereadable(target)
		execute 'edit ' .. fnameescape(target)
	endif
enddef


def g:CountryFetch(country: string)
	if s_running
		echom notebox.Label('getCountry.py') .. ' — zaten çalışıyor'
		return
	endif

	var parsed = notebox.SplitYear(country)
	var name = parsed[0]
	var year = parsed[1]
	if name == ''
		name = input(notebox.Prompt('getCountry.py'))
	endif
	if name == ''
		return
	endif
	if year != '' && year !~ '^\d\{4}$'
		echom notebox.Label('getCountry.py')
			.. ' — yıl 4 haneli olmalı (ör. 2025): ' .. year
		return
	endif

	if !exists('g:notes_directory') || g:notes_directory == ''
		g:notes_directory = '~/notes'
	endif
	var box = expand(g:notes_directory)
	if box == ''
		box = expand('~/notes')
	endif

	SetEnv(box)

	if get(g:, 'country_async', 1) == 0
		SyncRun(box, name, year)
		return
	endif

	s_lines = []
	s_partial = ''
	s_gates = {}
	s_orig_win = win_getid()
	s_running = true
	s_name = name
	s_year = year
	s_box = box

	execute 'botright new'
	setlocal buftype=nofile bufhidden=wipe noswapfile
	silent! file [Countryfetch]
	s_logbuf = bufnr('%')
	setlocal modifiable

	var subject = year == '' ? name : name .. ' (' .. year .. ')'
	notebox.Busy('getCountry.py', subject)
	# Once yalnizca tazelik kontrolleri calisir; bitince (GateExitCb) uretim
	# ayni günlük tamponunda devam eder. Boylece --check ag sorgulari vim'i
	# dondurmaz.
	job_start(GateArgs(name, year), {out_cb: OutCb, err_cb: OutCb,
		exit_cb: GateExitCb, cwd: box, mode: 'raw'})
enddef


def g:CountryDelete(country: string)
	var name = notebox.SplitYear(country)[0]
	if name == ''
		name = input(notebox.DeletePrompt('getCountry.py'))
	endif
	if name == ''
		return
	endif
	if !exists('g:notes_directory') || g:notes_directory == ''
		g:notes_directory = '~/notes'
	endif
	var box = expand(g:notes_directory)
	if box == ''
		box = expand('~/notes')
	endif
	SetEnv(box)
	if confirm(name .. ' için oluşturulan tüm otomatik bilgi notları silinsin mi?(E/H)',
		"&Evet\n&Hayır", 2) != 1
		echom 'Silme iptal edildi'
		return
	endif
	# JSON önbelleği (data/<iso3>/wbdata) ayrı sorulur; varsayılan koru.
	# Klasördeki Raporlar/, ciktilar/, eski/ gibi belgeler hiç etkilenmez.
	var extra = ''
	var cache = notebox.WbCacheInfo(name, box)
	if cache.exists && cache.files > 0
		if confirm(printf('%s için JSON önbelleği de silinsin mi? (%s — %d dosya)',
				name, cache.rel != '' ? cache.rel : cache.dir,
				cache.files), "&Evet\n&Hayır", 2) == 1
			extra = ' --delete-data'
		endif
	endif
	var cmd = 'cd ' .. shellescape(box)
		.. ' && ' .. shellescape(expand(g:country_python))
		.. ' ' .. shellescape(expand(g:country_script))
		.. ' ' .. shellescape(name) .. ' --delete' .. extra
	var out = systemlist(cmd)
	echom join(out, "\n")
	checktime
enddef


command -nargs=? Countryfetch call g:CountryFetch(<q-args>)
command -nargs=? Countrydelete call g:CountryDelete(<q-args>)

nnoremap <unique> <Plug>Countryfetch; :Countryfetch<CR>
if !hasmapto('<Plug>Countryfetch;')
	nnoremap <unique> <Leader>cf <Plug>Countryfetch;
endif

nnoremap <unique> <Plug>Countrydelete; :Countrydelete<CR>
if !hasmapto('<Plug>Countrydelete;')
	nnoremap <unique> <Leader>cD <Plug>Countrydelete;
endif

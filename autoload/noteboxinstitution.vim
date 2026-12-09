vim9script
import autoload 'notebox.vim'

# Kurum bilgi notu fetcher'lari icin ortak calistirici.
#
# plugin/vim-notebox-{tubitak,kosgeb,tuysgm,otherbn}.vim dosyalari yalnizca
# bir spec sozlugu + global fonksiyon/komut/esleme tanimlar; is mantigi
# burada tek yerde durur:
#   - tazelik kapisi (--check + REPORT_* ayristirma)
#   - senkron/asenkron calistirma ve [Xfetch] gunluk tamponu
#   - cikti yonlendirme (INDEX:), hedef notu acma
#   - silme
#
# Spec alanlari:
#   key        g:<key>_* ayarlari ve $NOTES_<KEY>_REPORT_MAX_AGE_DAYS
#   cmd        komut/global fonksiyon adi (Tubitak -> :Tubitakfetch)
#   script     Python betiginin dosya adi (log etiketlerinde de kullanilir)
#   label      silme onayindaki kurum adi
#   dir        <plugin>/scripts dizini
#   fetch_map, delete_map   varsayilan normal-mod eslemeleri

# key -> {lines, partial, logbuf, orig_win, running}
var states: dict<dict<any>> = {}


def State(spec: dict<any>): dict<any>
	var key = spec.key
	if !has_key(states, key)
		states[key] = {lines: [], partial: '', logbuf: -1, orig_win: 0,
			running: false}
	endif
	return states[key]
enddef


def Label(spec: dict<any>): string
	return notebox.Label(spec.script)
enddef


def Python(spec: dict<any>): string
	return get(g:, spec.key .. '_python', spec.dir .. '/venv/bin/python3')
enddef


def Script(spec: dict<any>): string
	return get(g:, spec.key .. '_script', spec.dir .. '/' .. spec.script)
enddef


def Box(): string
	if !exists('g:notes_directory') || g:notes_directory == ''
		g:notes_directory = '~/notes'
	endif
	var box = expand(g:notes_directory)
	if box == ''
		box = expand('~/notes')
	endif
	return box
enddef


def LogLine(spec: dict<any>, line: string)
	var st = State(spec)
	st.lines->add(line)
	if st.logbuf > 0 && bufexists(st.logbuf)
		appendbufline(st.logbuf, '$', line)
	endif
enddef


def OutCb(spec: dict<any>, _ch: channel, msg: string)
	var st = State(spec)
	st.partial = st.partial .. msg
	while true
		var nl = stridx(st.partial, "\n")
		if nl < 0
			break
		endif
		var line = strpart(st.partial, 0, nl)
		st.partial = strpart(st.partial, nl + 1)
		LogLine(spec, line)
		notebox.Step(line)
	endwhile
enddef


def TargetFromOutput(spec: dict<any>): string
	var st = State(spec)
	if st.partial != ''
		LogLine(spec, st.partial)
		st.partial = ''
	endif
	var target = ''
	for line in st.lines
		if line =~ '^INDEX: '
			target = substitute(line, '^INDEX: ', '', '')
		endif
	endfor
	return target
enddef


def CloseLog(spec: dict<any>)
	var st = State(spec)
	if st.logbuf > 0 && bufexists(st.logbuf)
		var wi = bufwinid(st.logbuf)
		if wi != -1
			win_execute(wi, 'close')
		endif
	endif
enddef


def ExitCb(spec: dict<any>, _j: job, status: number)
	var st = State(spec)
	st.running = false
	var target = TargetFromOutput(spec)
	if target != '' && filereadable(target)
		CloseLog(spec)
		if st.orig_win != 0 && win_id2win(st.orig_win) > 0
			win_gotoid(st.orig_win)
		endif
		execute 'edit ' .. fnameescape(target)
		if status != 0
			echom Label(spec)
				.. ' — tamamlandı (bazı adımlar HATA verdi; çıktıya bakın)'
		else
			echom Label(spec) .. ' — tamamlandı'
		endif
	else
		echom Label(spec)
			.. ' — bitti ama hedef üretilemedi; günlük penceresine bakın'
	endif
enddef


def ParseReport(out: list<string>): dict<any>
	var res = {exists: '', fresh: 0, text: ''}
	for line in out
		if line =~ '^REPORT_EXISTS: '
			res.exists = substitute(line, '^REPORT_EXISTS: ', '', '')
		elseif line =~ '^REPORT_FRESH: '
			res.fresh = str2nr(substitute(line, '^REPORT_FRESH: ', '', ''))
		elseif line =~ '^REPORT_AGE_TEXT: '
			res.text = substitute(line, '^REPORT_AGE_TEXT: ', '', '')
		endif
	endfor
	return res
enddef


# {run: bool, target: path}
def Gate(spec: dict<any>, box: string, name: string): dict<any>
	if get(g:, spec.key .. '_report_check', 1) == 0
		return {run: true, target: ''}
	endif
	var cmd = 'cd ' .. shellescape(box)
		.. ' && ' .. shellescape(expand(Python(spec)))
		.. ' ' .. shellescape(expand(Script(spec)))
		.. ' ' .. shellescape(name) .. ' --check'
	notebox.Checking(spec.script)
	var r = ParseReport(systemlist(cmd))
	if r.exists == ''
		return {run: true, target: ''}
	endif
	if r.fresh == 1
		echom Label(spec) .. ' atlandı: ' .. r.text .. ' ('
			.. get(g:, spec.key .. '_report_max_age_days', 30)
			.. ' günden yeni)'
		return {run: false, target: r.exists}
	endif
	if get(g:, spec.key .. '_report_ask', 1) != 0
		if confirm(Label(spec) .. "\n" .. r.text
			.. "\nYeni rapor oluşturulsun mu?",
			"&Evet\n&Hayır", 2) != 1
			echom Label(spec) .. ' atlandı: ' .. r.text
			return {run: false, target: r.exists}
		endif
	endif
	return {run: true, target: ''}
enddef


def OpenTarget(target: string)
	checktime
	if target != '' && filereadable(target)
		execute 'edit ' .. fnameescape(target)
	endif
enddef


def SetEnv(spec: dict<any>, box: string)
	$NOTES_DIR = box
	notebox.ExportSkeleton(box)
	$NOTES_BIB_DIR = notebox.BibDir(box)
	$NOTES_AUTOHUB = get(g:, 'notes_autohub', 1) ? '1' : '0'
	setenv('NOTES_' .. toupper(spec.key) .. '_REPORT_MAX_AGE_DAYS',
		string(get(g:, spec.key .. '_report_max_age_days', 30)))
enddef


def SyncRun(spec: dict<any>, box: string, name: string)
	var gate = Gate(spec, box, name)
	if !gate.run
		OpenTarget(gate.target)
		return
	endif
	var cmd = 'cd ' .. shellescape(box)
		.. ' && ' .. shellescape(expand(Python(spec)))
		.. ' ' .. shellescape(expand(Script(spec)))
		.. ' --yes --force ' .. shellescape(name)
	notebox.Busy(spec.script, name)
	var out = systemlist(cmd)
	echom join(out, "\n")
	var target = ''
	for line in out
		if line =~ '^INDEX: '
			target = substitute(line, '^INDEX: ', '', '')
		endif
	endfor
	OpenTarget(target)
enddef


export def Fetch(spec: dict<any>, country: string)
	var st = State(spec)
	if st.running
		echom Label(spec) .. ' zaten çalışıyor'
		return
	endif

	var name = country
	if name == ''
		name = input(notebox.Prompt(spec.script))
	endif
	if name == ''
		return
	endif

	var box = Box()
	SetEnv(spec, box)

	if get(g:, spec.key .. '_async', 1) == 0
		SyncRun(spec, box, name)
		return
	endif

	var gate = Gate(spec, box, name)
	if !gate.run
		OpenTarget(gate.target)
		return
	endif

	st.lines = []
	st.partial = ''
	st.orig_win = win_getid()
	st.running = true

	execute 'botright new'
	setlocal buftype=nofile bufhidden=wipe noswapfile
	execute 'silent! file [' .. spec.cmd .. 'fetch]'
	st.logbuf = bufnr('%')
	setlocal modifiable
	notebox.Busy(spec.script, name)

	var cmd: list<string> = [expand(Python(spec)), expand(Script(spec)),
		'--yes', '--force', name]
	job_start(cmd, {
		out_cb: (ch, msg) => OutCb(spec, ch, msg),
		err_cb: (ch, msg) => OutCb(spec, ch, msg),
		exit_cb: (j, s) => ExitCb(spec, j, s),
		cwd: box,
		mode: 'raw',
	})
enddef


export def Delete(spec: dict<any>, country: string)
	var name = country
	if name == ''
		name = input(notebox.DeletePrompt(spec.script))
	endif
	if name == ''
		return
	endif

	var box = Box()
	SetEnv(spec, box)
	if confirm(name .. ' için oluşturulan ' .. spec.label
		.. ' bilgi notları silinsin mi?(E/H)', "&Evet\n&Hayır", 2) != 1
		echom 'Silme iptal edildi'
		return
	endif
	var cmd = 'cd ' .. shellescape(box)
		.. ' && ' .. shellescape(expand(Python(spec)))
		.. ' ' .. shellescape(expand(Script(spec)))
		.. ' ' .. shellescape(name) .. ' --delete'
	var out = systemlist(cmd)
	echom join(out, "\n")
	checktime
enddef

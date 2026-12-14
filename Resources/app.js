'use strict'
const $ = selector => document.querySelector(selector)
const escapeHTML = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const paths = {
  session:'M4 6h2m4 0h10M4 12h2m4 0h10M4 18h2m4 0h10',
  chat:'M20.5 11.5c0 4.7-3.8 8.5-8.5 8.5a9 9 0 0 1-4.1-1L3 20.5l1.4-4.8A8.5 8.5 0 1 1 20.5 11.5ZM8.5 10h7m-7 3.5h4.5',
  keep:'M12 2 4 5v6c0 5 3.2 8.4 8 11 4.8-2.6 8-6 8-11V5L12 2ZM8.7 11.7l2.2 2.2 4.7-4.8',
  generated:'M12 3l2.5 7.5L22 13l-7.5 2.5L12 23l-2.5-7.5L2 13l7.5-2.5L12 3Zm7-2v6M16 4h6M4 3v4M2 5h4',
  attachment:'m20 12-8.3 8.3a6 6 0 0 1-8.5-8.5l9-9a4 4 0 0 1 5.7 5.7L9 17.4a2 2 0 0 1-2.8-2.8l8-8',
  project:'M3 7V5a1 1 0 0 1 1-1h5l2 2h9a1 1 0 0 1 1 1v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7ZM3 9h18',
  backup:'M4 6a8 3.4 0 1 0 16 0 8 3.4 0 1 0-16 0Zm0 0v12a8 3.4 0 0 0 16 0V6M4 12a8 3.4 0 0 0 16 0',
  controls:'M3 6h12m4 0h2M3 12h3m4 0h11M3 18h11m4 0h3M15 6a2 2 0 1 0 4 0 2 2 0 1 0-4 0ZM6 12a2 2 0 1 0 4 0 2 2 0 1 0-4 0Zm8 6a2 2 0 1 0 4 0 2 2 0 1 0-4 0Z',
  account:'M5 21v-1a7 5 0 0 1 14 0v1M8 7a4 4 0 1 0 8 0 4 4 0 1 0-8 0Z',
  help:'M2 12a10 10 0 1 0 20 0 10 10 0 1 0-20 0ZM9 9a3 3 0 1 1 4 2.8q-1 .4-1 2.2m0 3h.01',
  scan:'M21 10a9 9 0 0 0-15-5L3 8m0-5v5h5M3 14a9 9 0 0 0 15 5l3-3m0 5v-5h-5',
  search:'M3 10.5a7.5 7.5 0 1 0 15 0 7.5 7.5 0 1 0-15 0ZM16 16l5 5',
  calendar:'M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2ZM3 10h18M8 3v4m8-4v4',
  sort:'M8 20V4L4 8m4-4 4 4m4-4v16l4-4m-4 4-4-4',
  down:'m6 9 6 6 6-6', right:'m9 6 6 6-6 6', arrow:'M4 12h16m-6-6 6 6-6 6',
  close:'m6 6 12 12M6 18 18 6', check:'m5 12 4 4 10-10',
  file:'M14 3H6q-1 0-1 1v16q0 1 1 1h12q1 0 1-1V8ZM14 3v6h5M9 13h6m-6 4h4',
  external:'M14 4h6v6m0-6L9 15m0-10H5a1 1 0 0 0-1 1v13a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-4',
  trash:'M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7'
}
function icon(name,size=18) {
  return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${paths[name]}"/></svg>`
}
const titles = {chat:'Chat history', session:'Sessions', keep:'Kept chats', generated:'Generated files', attachment:'Attachments', project:'Project outputs', backup:'Backups', controls:'Data controls'}
const kinds = {history:'Transcripts',generated:'Generated files',attachment:'Attachments',project:'Project outputs',backup:'Backup files'}
const dateFormat = new Intl.DateTimeFormat('en-US',{month:'short',day:'numeric',year:'numeric'})
const date = value => value ? dateFormat.format(value*1000) : '—'
const count = n => n.toLocaleString('en-US')
const quantity = (n,label) => count(n)+' '+label+(n===1?'':'s')
function bytes(n) {
  const i = Math.min(4, Math.floor(Math.log(Math.max(1,n))/Math.log(1000)))
  return +(n/1000**i).toFixed(i===0 ? 0 : 2)+' '+['B','KB','MB','GB','TB'][i]
}
const total = files => files.reduce((n,f) => n+f.size,0)
const basename = path => path.split('/').pop()
const shortPath = path => path.startsWith(db.home+'/') ? '~'+path.slice(db.home.length) : path
const selected = new Set()
const unlinked = f => ['generated','attachment'].includes(f.kind) && !chatMap.has(f.owner)
const bulk = () => matches.flatMap(r=>r.files).filter(f=>!unlinked(f))
const PAGE = 60
let db = {chats:[],files:[],warnings:[],dbNames:[],home:'',root:'',dbSize:0}, chatMap=new Map(), rows=[], matches=[], page=0, view='chat', status='checking', signingIn=false, timer
const isChat = () => ['chat','keep'].includes(view)
const dialog = $('dialog')
const query = $('input[type=search]')
const call = (action,params={}) => window.webkit.messageHandlers.cleanpro.postMessage({action,revision:db.revision,...params})
function notify(message) {
  clearTimeout(timer)
  $('#notice').textContent = message
  $('#notice').hidden = false
  timer = setTimeout(()=>$('#notice').hidden=true,5000)
}
function showProgress(n,total) { $('#busy strong').textContent = `Deleting local chats · ${n} of ${total}` }
async function refresh(action='scan', params={projects:db.projects || view==='project'}) {
  $('#busy strong').textContent = ({scan:'Scanning local files…',keep:'Saving your choice…',trash:'Reviewing files…',backup:'Copying and verifying databases…',delete:'Checking local chats…'})[action]
  $('#busy').hidden = false
  try {
    const result = await call(action,{...params,sessions:view==='session'})
    if (!result) return
    db = result
    chatMap = new Map(db.chats.map(c => [c.id,{...c,files:[],size:0}]))
    for (const file of db.files) {
      const chat = chatMap.get(file.owner)
      if (chat) { chat.files.push(file); chat.size += file.size }
    }
    if (action!=='keep') {
      selected.clear()
      $('#stamp').textContent='Scanned '+new Date().toLocaleTimeString('en-US',{hour:'numeric',minute:'2-digit'})
    } else {
      for (const id of selected) if (db.files[id].blocked) selected.delete(id)
    }
    render()
    if (db.note) notify(db.note)
    if (db.warnings.length) modal('Some folders were skipped',db.warnings.map(w=>`<p>${escapeHTML(w)}</p>`).join(''))
  } catch (error) {
    modal('Unable to finish',`<p>${escapeHTML(error.message)}</p><p>Scan again before making another selection.</p>`,button('scan','Rescan'))
  } finally { $('#busy').hidden = true }
}

function button(action,text,symbol='',style='primary',attrs='') {
  return `<button data-action="${action}" class="${style}" ${attrs}>${symbol?icon(symbol,16):''}${text}</button>`
}
function renderNav() {
  const group = (name,list) => `<h3>${name}</h3>`+list.map(key=>{
    let n = key==='chat' ? db.chats.length : key==='keep' ? db.chats.filter(c=>c.kept).length : null
    return button('go',titles[key]+(n===null?'':`<small>${n}</small>`), key,'side'+(key===view?' active':''),`data-view="${key}"`)
  }).join('')
  $('nav').innerHTML = group('Library',['chat','session','keep'])+group('Files',['generated','attachment','project'])+group('Manage',['backup','controls'])
  $('h1').textContent=titles[view]
}
function account() {
  const label = {chatgpt:'Signed in via Codex', other:'Other login method', signedOut:'Sign in via Codex', missing:'Codex CLI unavailable', checking:'Checking status…', error:'Check sign-in status'}
  $('#account').innerHTML=`<div class="avatar ${status==='chatgpt'?'on':''}">${icon('account',20)}</div><div>ChatGPT<small>${signingIn?'Waiting for sign-in…':label[status]}</small></div>${icon('right',15)}`
}
async function login(action) {
  signingIn=action==='login'
  account()
  try { status=await call(action) } catch(error) { status='error'; notify(error.message) }
  signingIn=false
  account()
}
const lastTurn = {inProgress:'In progress', completed:'Completed', interrupted:'Interrupted', failed:'Failed'}
const isChild = s => s.kind==='Subchat'||s.kind==='Side chat'
function sessionFilter(row) {
  switch ($('#scope select').value) {
    case 'sub': return isChild(row)
    case 'exec': return row.kind==='Exec'
    case 'running': return row.turn==='inProgress'
    case 'missing': return row.indexed && !row.logs
    case 'other': return !row.indexed
    default: return true
  }
}
function sessionRow(row,index) {
  const subtitle=chatMap.get(row.group)?.title
  const context=(isChild(row) && subtitle ? subtitle : basename(row.folder)) || 'Local record'
  return `<button class="grid entry sessionRow" data-action="sessionInfo" data-index="${index}">
    <span class="labels"><span><b>${escapeHTML(row.title)}</b>${row.archived?'<em>Archived</em>':''}</span>
      <small>${row.id.slice(-8)} · ${escapeHTML(context)}</small></span>
    <span>${row.kind}</span><span class="${row.turn==='inProgress'?'inProgress':''}">${lastTurn[row.turn]||'—'}</span>
    <span>${date(row.updated)}</span><span class="size">${row.logs}</span>${icon('right',15)}</button>`
}
function sessionInfo(row) {
  const group=chatMap.get(row.group)
  const detail=group ? 'Chat group · '+group.title : 'Historical reference only. There is no matching cleanup group.'
  modal(row.title,`<p>${escapeHTML(detail)}</p>
    <p>${row.kind} · ${quantity(row.logs,'transcript')} · ${date(row.updated)}</p>
    <p>Session ID · ${row.id}</p>
    ${row.parent?`<p>Parent ID · ${escapeHTML(row.parent)}</p>`:''}
    ${row.folder?`<p>${escapeHTML(shortPath(row.folder))}</p>`:''}
    <p>Last saved turn · ${lastTurn[row.turn]||'Unavailable'}. ${row.busy?'The writer lock is busy or unavailable.':''} Check Codex for current activity.</p>`,
    group?button('group','Find chat group','chat','primary',`data-group="${group.id}"`):'')
}
function summary() {
  if (view==='session') {
    const n=rows.filter(s=>s.indexed).length
    return `<div class="intro">${icon('session',22)}<div><b>${count(n)} indexed threads · ${count(rows.filter(isChild).length)} subchats · ${quantity(rows.length-n,'other record')}</b>
      <p>Read-only. Last turn shows saved activity and may be stale. Check Codex for live runs.</p></div></div>`
  }
  const files = db.files.filter(f=>kinds[f.kind] && !['project','backup'].includes(f.kind))
  if (view==='chat') {
    const groups=['history','generated','attachment'].map(key=>({key,size:total(files.filter(f=>f.kind===key))}))
    return `<div class="hero"><div><p>Local Codex files</p><div class="amount">${bytes(total(files))}<span>across ${quantity(files.length,'file')}</span></div>
      <div class="bar">${groups.filter(g=>g.size).map(g=>`<i class="${g.key}" data-weight="${g.size}"></i>`).join('')}</div>
      <div class="legend">${groups.map(g=>`<div><i class="${g.key}"></i>${kinds[g.key]} <b>${bytes(g.size)}</b></div>`).join('')}</div>
    </div><img src="archive.svg" alt=""></div>`
  }
  const text={
    keep:'Kept chats protect their linked files and shared project outputs. Click Kept to remove protection.',
    project:'Review these deliverables separately. A kept or pinned chat protects its project’s output folders.',
    generated:'Images and visualizations from Codex. Unlinked files may belong to chats you want to keep.',
    attachment:'Local attachment copies. Check unlinked files in Finder before selecting them.',
    backup:'Local copies of the chat databases. These can contain private messages and are reviewed separately.'
  }
  const hasUnlinked=rows.some(unlinked)
  return `<div class="intro">${icon(view,22)}<div><b>${quantity(rows.length,isChat()?'chat':'file')} · ${bytes(total(rows))}</b><p>${text[view]}</p></div>
  ${hasUnlinked?button('unlinked','Review unlinked','','outline'):''}
  ${view==='backup'?button('prepare','Create backup','backup','outline',db.dbNames.length?'':'disabled'):''}</div>`
}
function render() {
  renderNav()
  const controls = view==='controls'
  $('#toolbar').hidden=controls
  $('#summary').hidden=controls
  const sessions=view==='session'
  $('#scope').hidden=!sessions
  $('#age').hidden=sessions
  $('footer').hidden=controls
  if (controls) { dataControls(); return }
  rows = sessions ? (db.sessions || []) : isChat() ? [...chatMap.values()].filter(c=>view!=='keep'||c.kept) :
    db.files.filter(f=>f.kind===view).map(f=>({...f,files:[f],title:f.name,folder:f.path.substring(0,f.path.lastIndexOf('/'))}))
  $('#summary').innerHTML=summary()
  document.querySelectorAll('[data-weight]').forEach(node=>node.style.flexGrow=node.dataset.weight)
  query.placeholder=sessions?'Search by session ID, title or project':isChat()?'Search chats, projects or files':'Search files and folders'
  filterRows()
}
function filterRows() {
  const term=query.value.trim().toLowerCase()
  const age=Number($('#age select').value)
  const sort=$('#sort select').value
  const cutoff=Date.now()/1000-age*86400
  matches=rows.filter(row=>(view==='session'?sessionFilter(row):(!age || row.updated<cutoff)) &&
    (!term || String(row.id).toLowerCase().includes(term) || row.title.toLowerCase().includes(term) ||
    row.folder.toLowerCase().includes(term) || row.files?.some(f=>f.path.toLowerCase().includes(term)) ||
    chatMap.get(row.owner||row.group)?.title.toLowerCase().includes(term)))
  matches.sort((a,b)=> sort==='size' ? (view==='session'?b.logs-a.logs:b.size-a.size) : sort==='old' ? a.updated-b.updated : b.updated-a.updated)
  const unlinkedButton=$('[data-action=unlinked]')
  if (unlinkedButton) {
    const n=matches.filter(unlinked).length
    unlinkedButton.textContent='Review unlinked ('+count(n)+')'
    unlinkedButton.disabled=!n
  }
  page=Math.min(page,Math.max(0,Math.ceil(matches.length/PAGE)-1))
  table()
}
function checkbox(files,label,key) {
  const enabled=files.filter(f=>!f.blocked)
  const n=enabled.filter(f=>selected.has(f.id)).length
  return `<input type="checkbox" data-check="${key}" aria-label="${escapeHTML(label)}" title="${escapeHTML(label)}" ${enabled.length?'':'disabled'} ${n && n===enabled.length?'checked':''} ${n && n<enabled.length?'data-partial':''}>`
}
function rowHTML(row,index) {
  const blocked=row.blocked && (!isChat() || row.blocked!=='Kept') ? `<em>${row.blocked}</em>` : ''
  const folder=isChat() ? (basename(row.folder)||'Local chat') : shortPath(row.folder)
  const sub=!isChat() && ['generated','attachment'].includes(view)?(chatMap.get(row.owner)?.title || 'Unlinked') : folder
  const meta = row.archived ? ' · Archived' : ''
  const details=isChat() ? button('keep',row.kept?'Kept':'Keep','keep','keep'+(row.kept?' kept':''),`data-index="${index}" aria-pressed="${row.kept}"`) : button('reveal','Finder','search','keep',`data-file="${row.id}"`)
  return `<div class="grid entry ${row.files.some(f=>selected.has(f.id))?'chosen':''}" data-row="${index}">
    ${checkbox(row.files,'Select '+row.title,index)}
    <button class="identity" data-action="details" data-index="${index}" title="${escapeHTML(row.title+'\n'+row.folder)}">
      <span class="symbol ${view}">${icon(isChat()?'chat':view==='project'?'file':view,19)}</span>
      <span class="labels"><span><b>${escapeHTML(row.title)}</b>${blocked}</span><small>${icon(isChat()?'project':'file',13)}${escapeHTML(sub+meta)}</small></span>
    </button>
    <span class="number">${count(row.files.length)}</span><span class="date">${date(row.updated)}</span><b class="size">${bytes(row.size)}</b>
    ${details}${icon('right',15)}</div>`
}
function table() {
  const start=page*PAGE
  const sessions=view==='session'
  const scroll=$('.scroll')?.scrollTop || 0
  $('#table').className=sessions?'sessions':isChat()?'chats':'files'
  const head=sessions?`<div class="grid head"><span>Session <small>${count(matches.length)}</small></span><span>Type</span><span>Last turn</span><span>Updated</span><span class="size">Logs</span></div>`:
    `<div class="grid head">${checkbox(bulk(),'Select all eligible files in all matching rows','all')}<span>${isChat()?'Chat group':'File'} <small>${count(matches.length)}</small></span><span class="number">Files</span><span>${isChat()?'Last active':'Modified'}</span><span class="size">Size</span><span></span></div>`
  const empty=`<div class="empty">${icon(view,31)}<b>${rows.length?'No results':view==='keep'?'No kept chats yet':view==='backup'?'No local backups yet':'Nothing to show'}</b>
    <span>${rows.length?'Try another search or age filter.':view==='keep'?'Use Keep in Chat history to protect a chat.':view==='backup'?'Create a copy before deleting chat records.':'No matching local files were found.'}</span></div>`
  $('#table').innerHTML = head+`<div class="scroll">${matches.length?matches.slice(start,start+PAGE).map((row,i)=>sessions?sessionRow(row,start+i):rowHTML(row,start+i)).join(''):empty}</div>`
  $('.scroll').scrollTop=scroll
  document.querySelectorAll('[data-partial]').forEach(node=>node.indeterminate=true)
  footer(start)
}
function footer(start=page*PAGE) {
  const chosen=[...selected].map(id=>db.files[id])
  const pager=matches.length>PAGE ? `<div class="pager">${button('prev','','right','tiny',`aria-label="Previous page" ${page?'':'disabled'}`)}${start+1}–${Math.min(start+PAGE,matches.length)} of ${count(matches.length)}${button('next','','right','tiny',`aria-label="Next page" ${start+PAGE>=matches.length?'disabled':''}`)}</div>` : ''
  if (view==='session') {
    $('footer').innerHTML=icon('session',17)+' Select a session to inspect its record.<div class="spacer"></div>'+pager
    return
  }
  const info=chosen.length ? `<b>${count(chosen.length)} selected · ${bytes(total(chosen))}</b>${button('clear','Clear','','link')}` :
      `${icon('keep',17)} ${view==='backup'?'Backups stay on this Mac':'Kept and recent files are protected'}`
  $('footer').innerHTML=info+'<div class="spacer"></div>'+pager+button('review','Review cleanup '+icon('arrow',16),'','primary',chosen.length?'':'disabled')
}
function modal(title,html,actions='') {
  dialog.innerHTML=`<div class="dialogHead"><h2>${escapeHTML(title)}</h2>${button('close','','close','tiny','aria-label="Close"')}</div>
    <div class="dialogBody">${html}</div><div class="dialogFoot">${button('close',actions?'Cancel':'Done','','outline')}${actions}</div>`
  if (!dialog.open) dialog.showModal()
}
function fileList(files,review) {
  return `<div class="fileList">${files.map(f=>`<div>
     ${review?'':checkbox([f],f.name,'f'+f.id)}
     <div><b>${escapeHTML(f.name)}</b><small>${escapeHTML(shortPath(f.path))}</small>
     <small>${kinds[f.kind]} · ${date(f.updated)} · ${bytes(f.size)} ${f.blocked?'· '+f.blocked:''}</small></div>
     ${button('reveal','','search','tiny',`data-file="${f.id}" title="Show in Finder" aria-label="Show in Finder"`)}</div>`).join('')}</div>`
}
function dataControls() {
  const section = (title,text,action,label,symbol,style='outline')=>`<section><div><h2>${title}</h2><p>${text}</p></div>${button(action,label,symbol,style)}</section>`
  $('#table').className='controls'
  $('#table').innerHTML =
    section('Local database backups',`Save a verified copy of your local Codex chat databases (${bytes(db.dbSize)}). You can move those copies to Trash independently.`,'backups','Manage backups','backup')+
    section('Delete local chats','Permanently delete saved chats and their subchats through Codex. This changes local chat records and bypasses Trash. Your backups, project outputs and other files are reviewed separately.','permanent','Review chats','trash','danger')+
    section('Online history','In ChatGPT, open Settings → Data controls → Delete all chats, or delete individual chats in the sidebar. Check the account and workspace first. CleanPro’s Keep choices only apply locally.','online','Open ChatGPT','external')+
    `<p class="fine">Review separately saved files in Library or Space and any cloud tasks in their original service. Online deletion is confirmed there. CleanPro cannot remove or verify provider-side backups.</p>`
}
function reviewChats() {
  const eligible=db.chats.filter(c=>!c.blocked && c.indexed).sort((a,b)=>b.updated-a.updated)
  modal('Delete saved chats',`<p>Permanent local deletion through Codex. This includes the transcript and linked subchats. Kept, pinned and recent chats are excluded. Review project outputs and save any backup first. Deleting chats can remove project folders from future scans.</p>
    <label class="all"><input type="checkbox" id="allChats">Select all ${quantity(eligible.length,'eligible chat')}</label>
    <div class="fileList">${eligible.map(c=>`<label><input type="checkbox" data-delete="${c.id}"><div><b>${escapeHTML(c.title)}</b><small>${date(c.updated)} · ${quantity(c.members-1,'subchat')} · ${escapeHTML(basename(c.folder))}</small></div></label>`).join('')}</div>`,
    button('delete','Delete permanently','trash','danger','disabled'))
}
function fileReview() {
  const files=[...selected].map(id=>db.files[id])
  const warning= files.some(unlinked) ? 'This selection includes unlinked files that may belong to kept chats.' : view==='project' ? 'These may be finished deliverables shared by several chats.' :
    view==='backup' ? 'Removing backup files can leave a database snapshot incomplete.' :
    'Codex database records stay in place. A chat may no longer open after you move its transcript.'
  modal('Review cleanup',`<p><strong>${quantity(files.length,'file')} · ${bytes(total(files))}</strong></p><p>${warning} Check the paths below before moving these files to Trash.</p>`+
    fileList(files,true),button('trash','Move to Trash','trash','danger'))
}
function go(next) {
  if(next===view) return
  view=next
  page=0
  selected.clear()
  query.value=''
  $('#age select').value='0'
  $('#scope select').value='all'
  $('#sort select').options[0].text=next==='session'?'Most logs':'Largest first'
  $('#sort select').value=['backup','session'].includes(next)?'new':'size'
  updateFilters()
  render()
  if ($('.scroll')) $('.scroll').scrollTop=0
  if(view==='session' || (view==='project' && !db.projects)) refresh()
}
document.addEventListener('click',async event=>{
  const target=event.target.closest('button')
  const entry=event.target.closest('[data-row]')
  if (!target && (!entry || event.target.matches('input'))) return
  const action=target?.dataset.action || 'details'
  const row=matches[target?.dataset.index ?? entry?.dataset.row]
  const file=Number(target?.dataset.file)
  if (['close','scan','trash','delete','backup','login','status'].includes(action)) dialog.close()
  switch(action) {
    case 'go': go(target.dataset.view); break
    case 'scan': refresh(); break
    case 'sessionInfo': sessionInfo(row); break
    case 'group':
      dialog.close()
      go('chat')
      query.value=target.dataset.group
      resetList()
      break
    case 'keep': refresh('keep',{chats:[row.id],enabled:!row.kept}); break
    case 'details':
      modal(row.title,`<p>${escapeHTML(shortPath(row.folder))}</p><p>${quantity(row.files.length,'file')} · ${bytes(row.size)}${row.members>1?' · '+quantity(row.members-1,'subchat'):''}${row.blocked?' · '+row.blocked:''}</p>`+
        (row.files.length?fileList(row.files,false):'<p>Only a database entry remains for this chat.</p>')); break
    case 'reveal': try { await call('reveal',{files:[file]}) } catch(e){notify(e.message)} break
    case 'clear': selected.clear(); table(); break
    case 'prev': case 'next': page+=action==='prev'?-1:1; table(); $('.scroll').scrollTop=0; break
    case 'unlinked': {
      const list=matches.filter(unlinked)
      const n=list.filter(f=>!f.blocked).length
      modal('Unlinked files',`<p>Found ${quantity(list.length,'matching file')} without a known chat. Select All skips unlinked files because they may belong to kept chats. Check the paths before adding them.</p>`+fileList(list,true),
        button('addUnlinked','Select '+quantity(n,'eligible file'),'','primary',n?'':'disabled'))
      break
    }
    case 'addUnlinked':
      for (const f of matches) if(unlinked(f) && !f.blocked) selected.add(f.id)
      dialog.close(); table(); break
    case 'review': fileReview(); break
    case 'trash': refresh('trash',{files:[...selected]}); break
    case 'prepare':
      modal('Back up local databases',`<p>Copy ${escapeHTML(db.dbNames.join(', '))} (${bytes(db.dbSize)}) to <b>${escapeHTML(shortPath(db.root))}/cleanpro/backups</b>.</p><p>Each database is saved separately. These unencrypted copies may contain sensitive messages. They exclude transcript and attachment files. A backup alone cannot restore an entire chat.</p>`,button('backup','Create backup','backup')); break
    case 'backup': refresh('backup',{}); break
    case 'backups': go('backup'); break
    case 'permanent': reviewChats(); break
    case 'delete': refresh('delete',{chats:[...dialog.querySelectorAll('[data-delete]:checked')].map(node=>node.dataset.delete)}); break
    case 'online': call('online'); break
    case 'account':
      modal('ChatGPT account',`<p>${status==='chatgpt'?'Signed in with ChatGPT through the local Codex CLI.':status==='missing'?'Install the Codex CLI to use ChatGPT sign-in.':status==='other'?'Codex is using another authentication method. Signing in can change the account used by Codex.':'Sign in through the Codex browser flow.'}</p>
        <p>Sign-in is optional. Scans cover this Mac user’s local Codex folder across accounts. Your browser may use a different account.</p>`,
        button('status','Refresh status','scan','outline')+(!signingIn && ['other','signedOut','error'].includes(status)?button('login','Sign in with ChatGPT'):'')); break
    case 'login': case 'status': login(action); break
    case 'help':
      modal('How cleanup works',`<p><strong>Keep</strong> protects a chat, its subchats, linked files and the output folders of its projects. Pinned chats are also protected. Active chats and files changed in the last 15 minutes are locked.</p>
      <p><strong>Review</strong> any chat to select individual files. The header checkbox selects eligible results on every page, including matches outside the current page. Switching sections or rescanning clears your selection.</p>
      <p><strong>Trash</strong> keeps files until you empty it in Finder. Deleting transcript files can prevent chats from reopening. Local records, database backups and online history have separate controls.</p>
      <p><strong>Scope</strong> includes transcripts, generated images, visualizations and attachment copies in ${escapeHTML(shortPath(db.root||''))}. Project outputs scans output/ and outputs/ inside indexed projects under your home folder. Hidden items, symbolic links and packages are skipped.</p>`); break
  }
})
document.addEventListener('change',event=>{
  const input=event.target
  if(input.matches('select')) { updateFilters(); resetList(); return }
  if(input.id==='allChats'||input.hasAttribute('data-delete')) {
    const checks=[...dialog.querySelectorAll('[data-delete]')]
    if(input.id==='allChats') checks.forEach(c=>c.checked=input.checked)
    const n=checks.filter(c=>c.checked).length
    $('#allChats').checked=!!n && n===checks.length
    $('#allChats').indeterminate=!!n && n<checks.length
    const del=dialog.querySelector('[data-action=delete]')
    del.disabled=!n
    del.textContent=n?`Delete ${n} permanently`:'Delete permanently'
    return
  }
  const key=input.dataset.check
  if (!key) return
  const files=key==='all'?bulk():key.startsWith('f')?[db.files[Number(key.slice(1))]]:matches[Number(key)].files
  for (const f of files) if (!f.blocked) input.checked?selected.add(f.id):selected.delete(f.id)
  for (const box of document.querySelectorAll('#table input[data-check]')) {
    const key=box.dataset.check
    const list=(key==='all'?bulk():matches[Number(key)].files).filter(f=>!f.blocked)
    const n=list.filter(f=>selected.has(f.id)).length
    box.checked=n>0 && n===list.length
    box.indeterminate=n>0 && n<list.length
    if(key!=='all') box.closest('.entry').classList.toggle('chosen',n>0)
  }
  footer()
})
function resetList() { page=0; filterRows(); $('.scroll').scrollTop=0 }
function updateFilters() {
  for(const select of document.querySelectorAll('select')) select.parentNode.querySelector('span').textContent=select.selectedOptions[0].text
}
function filter(id,title,symbol,options) {
  $(id).innerHTML=icon(symbol,16)+'<span></span>'+icon('down',14)+`<select aria-label="${title}">${options.map(([v,label])=>`<option value="${v}">${label}</option>`).join('')}</select>`
}
filter('#age','File age','calendar',[[0,'Any age'],[7,'Over 7 days'],[30,'Over 30 days'],[90,'Over 90 days'],[180,'Over 180 days'],[365,'Over 1 year']])
filter('#scope','Session type','session',[['all','All sessions'],['sub','Subchats'],['exec','Exec runs'],['running','In progress'],['missing','No transcript'],['other','Other records']])
filter('#sort','Sort by','sort',[['size','Largest first'],['new','Newest first'],['old','Oldest first']])
updateFilters()
query.addEventListener('input',resetList)
document.addEventListener('keydown',e=>{if ((e.metaKey||e.ctrlKey)&&e.key==='f'&&!dialog.open&&view!=='controls'){e.preventDefault();query.focus();query.select()}})
$('#search span').innerHTML=icon('search')
$('#help').innerHTML=icon('help')+'How cleanup works'
$('#scan').innerHTML=icon('scan',16)+'Rescan'
renderNav()
login('status')
refresh()

(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const label = {editor:'编辑', reviewer:'审片人', viewer:'只读', approve:'已通过', changes:'已退修', pending:'审片中'};
  let token = '', info, revision, movie, busy = false;
  const notify = text => { $('notice').textContent = text || ''; };
  const endpoint = rev => '/api/rev/' + rev;
  const epoch = () => ({rev: info.versions[0]?.rev || 0, seq: info.versions[0]?.seq || 0});
  const post = (op, extra) => api('/api/' + op, {method:'POST',
    headers:{'Content-Type':'application/json'}, body:JSON.stringify({...epoch(), ...extra})});
  const show = (id, condition) => { $(id).hidden = !condition; };

  async function api(path, options={}, blob=false) {
    const response = await fetch(path, {...options,
      headers:{...options.headers, Authorization:'Bearer ' + token},
      mode:'same-origin', credentials:'omit', cache:'no-store', redirect:'error'});
    if (response.status === 401 && info) location.reload();
    if (!response.ok) throw new Error((await response.json()).error);
    return blob ? response.blob() : response.json();
  }

  async function run(action) {
    if (busy) return;
    busy = true;
    const selected = revision?.rev;
    $('room').inert = true;
    notify('');
    try { await action(); }
    catch (error) {
      notify(error.message || '请求失败，请刷新确认。');
      if (selected) $('version').value = selected;
    } finally { $('room').inert = false; busy = false; }
  }

  function unmountMovie() {
    $('video').pause();
    $('video').removeAttribute('src');
    $('video').load();
    if (movie) URL.revokeObjectURL(movie);
    movie = undefined;
    show('video', false);
  }

  function resetSession() {
    token = '';
    $('key').value = '';
    unmountMovie();
    info = revision = undefined;
    show('room', false);
  }
  $('logout').onclick = () => { resetSession(); location.reload(); };
  window.addEventListener('pagehide', resetSession);
  window.addEventListener('pageshow', event => { if (event.persisted) location.reload(); });

  const rate = record => (record.rateNumerator ?? record.fps) / (record.rateDenominator ?? 1);
  function seconds(frame, record) {
    return frame * (record.rateDenominator ?? 1) / (record.rateNumerator ?? record.fps);
  }

  async function play(frame=0) {
    if (!revision?.clipHash) return;
    const player = $('video');
    if (!movie) {
      const data = await api(endpoint(revision.rev) + '/film', {}, true);
      const url = URL.createObjectURL(data);
      try {
        await new Promise((resolve, reject) => {
          player.onloadedmetadata = resolve;
          player.onerror = () => reject(new Error('浏览器无法解码预览片。请核对源文件。'));
          player.src = url;
        });
      } catch (error) { URL.revokeObjectURL(url); throw error; }
      movie = url;
      show('play', false);
      show('video', true);
    }
    if (Math.abs(player.duration * rate(revision) - revision.frames) > 1)
      notify('预览时长与工程不一致。意见以工程帧为准，请核对后再审。');
    player.pause();
    player.currentTime = seconds(frame, revision);
    $('frame').value = frame;
  }

  function paint() {
    const head = info.versions[0];
    const current = revision && revision.rev === head.rev && revision.status === 'pending';
    const canVote = current && info.role === 'reviewer' && revision.actor !== info.actor;
    const editor = info.role === 'editor';
    const url = $('version');
    url.replaceChildren();
    for (const item of info.versions) {
      const option = document.createElement('option');
      option.textContent = 'v' + item.rev + ' · ' + label[item.status] + ' · ' + item.actor;
      option.value = item.rev;
      option.selected = item.rev === revision.rev;
      url.append(option);
    }
    url.disabled = !head;
    $('title').textContent = revision?.title || '尚未提交版本';
    $('identity').textContent = info.space + ' / ' + info.actor + ' · ' + label[info.role] +
      ' · ' + new Date(info.expires * 1000).toLocaleString() + ' 到期';
    show('room', true);
    show('logout', true);
    show('welcome', false);
    show('downloads', revision);
    show('restore', editor && revision && revision.rev !== head.rev);
    show('upload', editor && (!revision || revision.rev === head.rev));
    show('actions', canVote);
    show('commentBox', current && info.role !== 'viewer');
    show('play', revision?.clipHash && !movie);
    show('empty', !revision?.clipHash);
    show('locate', revision?.clipHash);
    if (!revision) {
      $('policy').textContent = editor ? '请提交首版工程。' : '等待编辑提交首版。';
      return;
    }
    $('status').textContent = 'v' + revision.rev + ' · ' + label[revision.status] +
      (revision.restored ? ' · 源自 v' + revision.restored : '');
    const fpsLabel = revision.rateNumerator ? revision.rateNumerator + '/' + revision.rateDenominator : revision.fps;
    $('spec').textContent = fpsLabel + ' fps / '  + revision.frames + ' 帧 · ' +
      new Date(revision.created * 1000).toLocaleString();
    $('digest').textContent = '工程 SHA-256 · ' + revision.sha256 +
      (revision.clipHash ? ' / 片源 · ' + revision.clipHash : '');
    $('frame').max = revision.frames - 1;
    const closed = new Set(revision.events.filter(e => e.kind === 'resolve').map(e => e.ref));
    const comments = revision.events.filter(e => e.kind === 'comment');
    const open = comments.length - closed.size;
    $('count').textContent = open + ' 待处理 / ' + comments.length;
    $('notes').replaceChildren();
    for (const item of comments) {
      const row = document.createElement('div'), jump = document.createElement('button');
      const text = document.createElement('p'), actor = document.createElement('small');
      row.className = closed.has(item.seq) ? 'note closed' : 'note';
      jump.textContent = 'f' + item.frame;
      jump.disabled = !revision.clipHash;
      jump.onclick = () => run(() => play(item.frame));
      actor.textContent = item.actor + (closed.has(item.seq) ? ' · 已解决' : '');
      text.textContent = item.message;
      row.append(jump, actor, text);
      if (current && info.role !== 'viewer' && item.actor === info.actor && !closed.has(item.seq)) {
        const resolve = document.createElement('button');
        resolve.textContent = '标为已解决';
        resolve.onclick = () => run(async () => { await post('resolve', {ref:item.seq}); await refresh(); });
        row.append(resolve);
      }
      $('notes').append(row);
    }
    $('changes').disabled = !open;
    $('approve').disabled = !!open;
    $('policy').textContent = revision.status !== 'pending'
      ? '已锁定 · ' + revision.events.at(-1).actor + ' · ' + label[revision.status] + '。更改须提交新版本。'
      : !current ? '历史版本只读。' : canVote
      ? '有未解决意见时可退修；全部关闭后可通过。审片结论将锁定此版。'
      : info.role === 'viewer' ? '只读访问。' : '只有原评论人可关闭意见，且提交人不能审核自己的版本。';
  }

  async function refresh(rev) {
    const next = await api('/api/info');
    const id = rev || next.versions[0]?.rev;
    const record = id ? await api(endpoint(id)) : undefined;
    if (record && next.versions.find(v => v.rev === id)?.seq !== record.seq)
      throw new Error('审片库已更新，请再次刷新。');
    if (revision?.rev !== id) {
      unmountMovie();
      $('frame').value = '0';
      $('text').value = '';
    }
    info = next;
    revision = record;
    paint();
  }

  $('enter').onclick = () => run(async () => {
    token = $('key').value.trim();
    $('key').value = '';
    if (!/^[a-zA-Z0-9_-]{43}$/.test(token)) throw new Error('访问码不符合格式。');
    await refresh();
  });
  $('key').onkeydown = e => { if (e.key === 'Enter') $('enter').click(); };
  $('refresh').onclick = () => run(() => refresh());
  $('version').onchange = () => run(() => refresh(Number($('version').value)));
  $('play').onclick = () => run(() => play());
  $('locate').onclick = () => {
    if (!movie) return notify('请先载入预览片。');
    $('video').pause();
    $('frame').value = Math.min(revision.frames - 1, Math.floor($('video').currentTime * rate(revision) + 1e-6));
  };
  $('comment').onclick = () => run(async () => {
    if (!$('frame').value || !$('frame').checkValidity()) throw new Error('请填写有效的工程帧号。');
    await post('comment', {frame:Number($('frame').value), text:$('text').value});
    $('text').value = '';
    await refresh();
  });
  for (const choice of ['approve','changes']) $(choice).onclick = () => run(async () => {
    if (!confirm('确认将 v' + revision.rev + ' 标为「' + label[choice] + '」并锁定此版本？')) return;
    await post('decision', {choice}); await refresh();
  });
  $('restore').onclick = () => run(async () => {
    if (!confirm('将 v' + revision.rev + ' 的工程及预览片复制为新版本？不会删除历史。')) return;
    await post('restore', {source:revision.rev}); await refresh();
  });
  $('publish').onclick = () => run(async () => {
    const source = $('source').files[0], film = $('clip').files[0];
    if (!source || !source.name.toLowerCase().endsWith('.animuse')) throw new Error('请选择 .animuse 工程。');
    if (source.size > 16*1048576 || film?.size > 32*1048576) throw new Error('文件过大，请参照大小限制。');
    const base = epoch();
    if (!confirm('提交 ' + source.name + (film ? ' 和 ' + film.name : '') + ' 到 ' + info.space +
        '？同库成员均能下载完整文件。')) return;
    await api('/api/publish', {method:'POST', body:new Blob(film ? [source,film] : [source]),
      headers:{'Content-Type':'application/octet-stream','X-Source-Length':String(source.size),
        'X-Review-Rev':String(base.rev),'X-Review-Seq':String(base.seq)}});
    $('source').value = $('clip').value = '';
    await refresh();
  });
  for (const kind of ['file','receipt']) $(kind).onclick = () => run(async () => {
    const data = await api(endpoint(revision.rev) + '/' + kind, {}, true);
    const link = document.createElement('a');
    link.href = URL.createObjectURL(data);
    link.download = info.space + '-v' + revision.rev + (kind === 'file' ? '.animuse' : '.json');
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 30000);
  });
  // Never replace the version under somebody's in-progress notes.
  setInterval(async () => {
    if (!info || busy || document.hidden) return;
    const snapshot = info;
    try {
      const current = await api('/api/info');
      if (snapshot === info && !busy && (epoch().rev !== (current.versions[0]?.rev || 0) ||
          epoch().seq !== (current.versions[0]?.seq || 0))) notify('其他成员已有更新。请先刷新核对版本。');
    } catch (_) { if (snapshot === info) notify('未能检查更新，请手动刷新。'); }
  }, 7000);
})();

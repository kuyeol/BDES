(function () {
  const siteTitleEl = document.getElementById('siteTitle');
  const topNavEl = document.getElementById('topNav');
  const sidebarEl = document.getElementById('sidebar');
  const mainEl = document.getElementById('app');
  const footerEl = document.getElementById('siteFooter');
  const themeBtn = document.getElementById('themeBtn');
  const toggleAnswersBtn = document.getElementById('toggleAnswersBtn');

  let curriculum = null;
  const subjectCache = new Map(); // "stageId/slug" -> data | null

  // ---------- 다크 모드 ----------
  function applyTheme(dark) {
    document.body.classList.toggle('dark', dark);
    if (themeBtn) themeBtn.textContent = dark ? '라이트' : '다크';
  }
  const savedTheme = localStorage.getItem('theme');
  if (savedTheme) applyTheme(savedTheme === 'dark');
  else if (window.matchMedia?.('(prefers-color-scheme: dark)').matches) applyTheme(true);

  themeBtn?.addEventListener('click', () => {
    const next = !document.body.classList.contains('dark');
    applyTheme(next);
    localStorage.setItem('theme', next ? 'dark' : 'light');
  });

  // ---------- 정답 일괄 토글 (main 내부만) ----------
  function syncAnswerBtn() {
    const items = Array.from(mainEl.querySelectorAll('details'));
    toggleAnswersBtn.hidden = items.length === 0;
    if (items.length > 0) {
      toggleAnswersBtn.textContent = items.every(d => d.open) ? '정답 숨기기' : '정답 펼치기';
    }
  }

  toggleAnswersBtn?.addEventListener('click', () => {
    const items = Array.from(mainEl.querySelectorAll('details'));
    const open = !items.every(d => d.open);
    items.forEach(d => (d.open = open));
    syncAnswerBtn();
  });

  mainEl.addEventListener('toggle', e => {
    if (e.target.tagName === 'DETAILS') syncAnswerBtn();
  }, true);

  // ---------- KaTeX 수식 렌더링 ----------
  function renderMath() {
    if (typeof window.renderMathInElement === 'function') {
      window.renderMathInElement(mainEl, {
        delimiters: [
          { left: '$$', right: '$$', display: true },
          { left: '$', right: '$', display: false }
        ],
        throwOnError: false
      });
    } else {
      window.addEventListener('load', () => {
        if (typeof window.renderMathInElement === 'function') {
          window.renderMathInElement(mainEl, {
            delimiters: [
              { left: '$$', right: '$$', display: true },
              { left: '$', right: '$', display: false }
            ],
            throwOnError: false
          });
        }
      }, { once: true });
    }
  }

  // ---------- 데이터 로더 ----------
  async function loadSubjectData(stageId, slug) {
    const key = `${stageId}/${slug}`;
    if (subjectCache.has(key)) return subjectCache.get(key);
    try {
      const res = await fetch(`data/${stageId}/${slug}.json`);
      if (!res.ok) throw new Error(res.statusText);
      const data = await res.json();
      subjectCache.set(key, data);
      return data;
    } catch {
      subjectCache.set(key, null);
      return null;
    }
  }

  async function preloadStageSubjects(stage) {
    const tasks = [];
    for (const p of stage.periods || []) {
      for (const s of p.subjects || []) {
        tasks.push(loadSubjectData(stage.id, s.slug));
      }
    }
    await Promise.all(tasks);
  }

  function hasContent(subData) {
    return Boolean(subData && ((subData.domains?.length || 0) > 0 || (subData.sections?.length || 0) > 0));
  }

  function resolveDomain(val, domains) {
    if (val === undefined || val === null || val === '' || !domains?.length) return null;
    const str = String(val).trim();
    if (/^\d+$/.test(str)) {
      const idx = Number(str);
      if (idx >= 1 && idx <= domains.length) {
        const node = domains[idx - 1];
        return { index: idx, title: typeof node === 'string' ? node : node.title };
      }
    } else {
      for (let i = 0; i < domains.length; i++) {
        const t = typeof domains[i] === 'string' ? domains[i] : domains[i].title;
        if (t === str) return { index: i + 1, title: t };
      }
    }
    return null;
  }

  function buildDomainQuestionMap(sections, domains) {
    const map = {};
    let qIndex = 0;
    for (const sec of sections || []) {
      for (const item of sec.items || []) {
        if (item.type === 'passage') continue;
        qIndex++;
        const resolved = resolveDomain(item.domain, domains);
        if (resolved) {
          (map[resolved.index] ||= []).push({
            id: `q-${qIndex}`,
            label: item.number ?? qIndex
          });
        }
      }
    }
    return map;
  }

  // ---------- 공통 네비바 / 사이드바 ----------
  function renderTopNav(active) {
    const links = [
      `<a href="#/" class="${active === 'home' ? 'active' : ''}">홈</a>`,
      `<a href="#/schedule" class="${active === 'schedule' ? 'active' : ''}">시험 일정</a>`,
      ...curriculum.stages.map(st =>
          `<a href="#/${st.id}" class="${active === st.id ? 'active' : ''}">${st.title}</a>`
      )
    ];
    topNavEl.innerHTML = links.join('');
  }

  function renderSidebar(stage, activeSlug) {
    const out = [
      `<strong class="side-title">${stage.title}</strong>`,
      `<a href="#/${stage.id}" class="${activeSlug === null ? 'active' : ''}">과정 개요</a>`
    ];

    for (const p of stage.periods || []) {
      if (p.isBreak || !p.subjects?.length) continue;
      out.push(`<p class="side-group">${p.label}</p>`);

      for (const sub of p.subjects) {
        const subData = subjectCache.get(`${stage.id}/${sub.slug}`);
        const baseHash = `#/${stage.id}/${sub.slug}`;
        const isActive = sub.slug === activeSlug;
        const ready = Boolean(sub.ready || hasContent(subData));

        if (hasContent(subData)) {
          const openAttr = isActive ? ' open' : '';
          out.push(`<details class="side-sub${isActive ? ' active' : ''}"${openAttr}>`);
          out.push(`<summary>${sub.name}</summary>`);
          out.push(`<a href="${baseHash}">전체 보기</a>`);
          (subData.domains || []).forEach((d, i) => {
            const title = typeof d === 'string' ? d : d.title;
            out.push(`<a href="${baseHash}/domain-${i + 1}">${title}</a>`);
          });
          (subData.sections || []).forEach((sec, i) => {
            if (sec.title) out.push(`<a href="${baseHash}/sec-${i + 1}">${sec.title}</a>`);
          });
          out.push(`</details>`);
        } else {
          const cls = [isActive ? 'active' : '', ready ? '' : 'todo'].filter(Boolean).join(' ');
          out.push(`<a href="${baseHash}"${cls ? ` class="${cls}"` : ''}>${sub.name}</a>`);
        }
      }
    }

    out.push(`<a class="side-schedule" href="#/schedule/${stage.id}">이 과정 시험 일정 →</a>`);
    sidebarEl.innerHTML = out.join('');
    sidebarEl.hidden = false;
    document.body.classList.add('with-sidebar');
  }

  function hideSidebar() {
    sidebarEl.hidden = true;
    document.body.classList.remove('with-sidebar');
  }

  // ---------- 페이지 렌더러 ----------
  function renderHome() {
    hideSidebar();
    renderTopNav('home');
    document.title = `${curriculum.siteTitle} - ${curriculum.major}`;
    const items = curriculum.stages.map(st => `
      <li><a href="#/${st.id}">
        <span class="step">${st.step}</span>
        <strong>${st.title}</strong>
        <span class="desc">${st.shortDesc || ''}</span>
      </a></li>
    `).join('');

    mainEl.innerHTML = `
      <h2>${curriculum.siteTitle} (${curriculum.major} 전공)</h2>
      <p class="muted">상단 네비게이션에서 시험 일정 또는 과정별 학습 페이지로 이동하세요.</p>
      <ul class="stage-list">
        ${items}
        <li><a href="#/schedule">
          <span class="step">일정</span>
          <strong>전체 시험 일정</strong>
          <span class="desc">연간 일정, 입실시간, 합격기준, 교시별 과목표</span>
        </a></li>
      </ul>
    `;
    syncAnswerBtn();
  }

  function renderSchedule(anchor) {
    hideSidebar();
    renderTopNav('schedule');
    document.title = `시험 일정 - ${curriculum.siteTitle}`;

    const annualRows = curriculum.stages.filter(st => st.schedule).map(st => {
      const sc = st.schedule;
      return `
        <tr>
          <td><strong>${st.step}</strong></td>
          <td><a href="#/schedule/${st.id}">${sc.label || st.title}</a></td>
          <td class="dates">
            • <strong>온라인 원서접수</strong> : ${sc.apply}<br>
            • <strong>수험표 출력</strong> : ${sc.ticket}<br>
            • <strong>시험일</strong> : ${sc.examDate}<br>
            • <strong>합격자 발표</strong> : ${sc.result}
          </td>
        </tr>
      `;
    }).join('');

    const annualHtml = annualRows ? `
      <section class="schedule-block" id="annual-schedule">
        <h3>${curriculum.scheduleYear || '연간 시험일정'}</h3>
        <table class="annual-schedule">
          <thead><tr><th>과정</th><th>시험명</th><th>일정</th></tr></thead>
          <tbody>${annualRows}</tbody>
        </table>
      </section>
    ` : '';

    const stageBlocks = curriculum.stages.map(st => {
      const heading = st.id === '01-general' ? st.title : `${st.title} — ${curriculum.major}`;
      const passHtml = (st.passCriteria || []).join('<br>');
      const renderLinks = period => (period.subjects || []).map(sub => {
        const label = sub.underlined ? `<u>${sub.name}</u>` : sub.name;
        const cls = sub.ready ? '' : ' class="todo"';
        return `<a href="#/${st.id}/${sub.slug}"${cls}>${label}</a>`;
      }).join(' ');

      let tableHtml = '';
      if (st.layout === 'columns') {
        const ths = st.periods.map(p => `<th>${p.label}<br><small>${p.time} (${p.duration})</small></th>`).join('');
        const tds = st.periods.map(p => p.isBreak
            ? '<td></td>'
            : `<td>${p.note ? `<small class="note">${p.note}</small>` : ''}${renderLinks(p)}</td>`
        ).join('');
        tableHtml = `<table><thead><tr>${ths}</tr></thead><tbody><tr>${tds}</tr></tbody></table>`;
      } else {
        const rows = st.periods.map(p => p.isBreak
            ? `<tr><td>${p.label}</td><td>${p.time}<br>(${p.duration})</td><td></td></tr>`
            : `<tr><td>${p.label}</td><td>${p.time}<br>(${p.duration})</td><td class="left">${p.note ? `<small class="note">${p.note}</small>` : ''}${renderLinks(p)}</td></tr>`
        ).join('');
        tableHtml = `<table><thead><tr><th>교시</th><th>시간</th><th>시험과목명</th></tr></thead><tbody>${rows}</tbody></table>`;
      }

      return `
        <section class="schedule-block" id="${st.id}">
          <h3>${heading}</h3>
          <ul class="info-list">
            <li><strong>입실시간</strong>: ${st.admission}</li>
            <li><strong>합격기준</strong>: ${passHtml}</li>
          </ul>
          ${tableHtml}
          ${st.footnote ? `<p class="footnote">${st.footnote}</p>` : ''}
        </section>
      `;
    }).join('');

    mainEl.innerHTML = `
      <p class="breadcrumb"><a href="#/">홈</a> &gt; 시험 일정</p>
      <h2>과정별 시험 일정 (${curriculum.major})</h2>
      ${annualHtml}
      ${stageBlocks}
    `;
    syncAnswerBtn();
    scrollToAnchor(anchor);
  }

  async function renderStageOverview(stage) {
    renderTopNav(stage.id);
    await preloadStageSubjects(stage);
    renderSidebar(stage, null);
    document.title = `${stage.title} - ${curriculum.siteTitle}`;
    const heading = stage.id === '01-general' ? stage.title : `${stage.title} — ${curriculum.major}`;

    const list = [];
    for (const p of stage.periods || []) {
      if (p.isBreak) continue;
      for (const sub of p.subjects || []) {
        const subData = subjectCache.get(`${stage.id}/${sub.slug}`);
        const ready = Boolean(sub.ready || hasContent(subData));
        list.push(`<li><strong>${p.label}</strong> · <a href="#/${stage.id}/${sub.slug}"${ready ? '' : ' class="todo"'}>${sub.name}</a></li>`);
      }
    }

    mainEl.innerHTML = `
      <p class="breadcrumb"><a href="#/">홈</a> &gt; ${stage.title}</p>
      <h2>${heading}</h2>
      <p class="muted">왼쪽 사이드바에서 과목을 클릭하면 대영역과 섹션이 펼쳐집니다.</p>
      <h3>선택 과목</h3>
      <ul class="subject-index">${list.join('')}</ul>
      <h3>과정별 학습 메모</h3>
      <p class="muted">작성 예정</p>
    `;
    syncAnswerBtn();
  }

  function renderTree(nodes, depth = 0, qMap = {}) {
    return nodes.map((node, i) => {
      const idAttr = depth === 0 ? ` id="domain-${i + 1}"` : '';
      const qLinks = depth === 0 && qMap[i + 1]
          ? `<span class="domain-q-links">문제:${qMap[i + 1].map(q => `<a href="${q.href}">${q.label}</a>`).join('')}</span>`
          : '';

      if (typeof node === 'string') {
        return `<li${idAttr}>${node}${qLinks}</li>`;
      }
      const title = depth === 0 ? `<strong>${node.title}</strong>${qLinks}` : node.title;
      const children = node.children?.length
          ? `<ul>${renderTree(node.children, depth + 1, qMap)}</ul>`
          : '';
      return `<li${idAttr}>${title}${children}</li>`;
    }).join('');
  }

  async function renderSubject(stage, sub, anchor) {
    renderTopNav(stage.id);
    await preloadStageSubjects(stage);
    const subData = subjectCache.get(`${stage.id}/${sub.slug}`);
    renderSidebar(stage, sub.slug);
    document.title = `${sub.name} - ${stage.title}`;

    const baseHash = `#/${stage.id}/${sub.slug}`;
    const domains = subData?.domains || [];
    const sections = subData?.sections || [];

    const qMap = buildDomainQuestionMap(sections, domains);
    Object.values(qMap).forEach(arr => arr.forEach(q => (q.href = `${baseHash}/${q.id}`)));

    const domainHtml = domains.length
        ? `<h3>영역 구조</h3><ul class="tree">${renderTree(domains, 0, qMap)}</ul>`
        : `<h3>영역 구조</h3><p class="muted">작성 예정</p>`;

    let qIndex = 0;
    let gradable = 0;
    const secHtml = sections.map((sec, si) => {
      const titleHtml = sec.title ? `<h3 id="sec-${si + 1}">${sec.title}</h3>` : '';
      const itemsHtml = (sec.items || []).map(item => {
        if (item.type === 'passage') {
          const label = item.label ? `<p class="group-label">${item.label}</p>` : '';
          const blocks = (item.blocks || []).map(b => `
            <div class="passage">
              ${b.title ? `<p><strong>${b.title}</strong></p>` : ''}
              ${b.text ? `<p>${b.text}</p>` : ''}
              ${b.cite ? `<p class="cite">${b.cite}</p>` : ''}
            </div>
          `).join('');
          return label + blocks;
        }

        qIndex++;
        const num = item.number !== undefined ? `${item.number}. ` : '';
        const ans = item.answer ? String(item.answer).trim() : '';
        if (ans) gradable++;

        const resolved = resolveDomain(item.domain, domains);
        const domainLink = resolved
            ? `<a class="q-domain" href="${baseHash}/domain-${resolved.index}">${resolved.title} →</a>`
            : '';

        const choicesHtml = item.choices?.length
            ? `<ol class="choices${item.inline ? ' inline' : ''}">${
                item.choices.map((ch, ci) => {
                  const m = String(ch).trim().match(/^([①②③④⑤])/);
                  const val = m ? m[1] : String(ci + 1);
                  return `<li><label><input type="radio" name="q-${qIndex}" value="${val}" /><span>${ch}</span></label></li>`;
                }).join('')
            }</ol>`
            : '';

        const detHtml = ans
            ? `<details><summary>정답 보기</summary><strong>[정답] ${ans}</strong>${item.explanation ? ` ${item.explanation}` : ''}</details>`
            : '';

        return `
          <article class="question" id="q-${qIndex}"${ans ? ` data-answer="${ans}"` : ''}>
            ${domainLink}
            <p>${num}${item.question}<span class="q-feedback"></span></p>
            ${item.math ? `<div class="math-block">${item.math}</div>` : ''}
            ${item.box ? `<div class="q-box">${item.box}</div>` : ''}
            ${choicesHtml}
            ${detHtml}
          </article>
        `;
      }).join('');
      return titleHtml + itemsHtml;
    }).join('');

    const quizBar = gradable > 0 ? `
      <div class="quiz-bar">
        <button id="gradeQuizBtn" class="primary" type="button">결과 보기</button>
        <button id="resetQuizBtn" type="button">다시 풀기</button>
        <span id="quizResult" aria-live="polite"></span>
      </div>
    ` : '';

    mainEl.innerHTML = `
      <p class="breadcrumb"><a href="#/">홈</a> &gt; <a href="#/${stage.id}">${stage.title}</a> &gt; ${sub.name}</p>
      <h2>${sub.name}</h2>
      ${domainHtml}
      ${sections.length ? secHtml + quizBar : '<h3>시험 문제 예시</h3><p class="muted">작성 예정</p>'}
    `;

    bindQuiz();
    renderMath();
    syncAnswerBtn();
    scrollToAnchor(anchor);
  }

  function bindQuiz() {
    const gradeBtn = document.getElementById('gradeQuizBtn');
    const resetBtn = document.getElementById('resetQuizBtn');
    const resultEl = document.getElementById('quizResult');
    const questions = Array.from(mainEl.querySelectorAll('article.question[data-answer]'));

    const clearState = q => {
      q.classList.remove('is-correct', 'is-wrong', 'is-unanswered');
      q.querySelectorAll('label').forEach(l => l.classList.remove('correct-choice', 'wrong-choice'));
      const fb = q.querySelector('.q-feedback');
      if (fb) fb.textContent = '';
    };

    gradeBtn?.addEventListener('click', () => {
      let correct = 0, wrong = 0, unanswered = 0;
      questions.forEach(q => {
        clearState(q);
        const answer = q.dataset.answer.trim();
        const checked = q.querySelector('input[type="radio"]:checked');
        const rightInput = Array.from(q.querySelectorAll('input[type="radio"]')).find(r => r.value === answer);
        const fb = q.querySelector('.q-feedback');
        const det = q.querySelector('details');

        rightInput?.closest('label').classList.add('correct-choice');

        if (!checked) {
          unanswered++;
          q.classList.add('is-unanswered');
          if (fb) fb.textContent = `미선택 (정답: ${answer})`;
        } else if (checked.value === answer) {
          correct++;
          q.classList.add('is-correct');
          if (fb) fb.textContent = '정답';
        } else {
          wrong++;
          q.classList.add('is-wrong');
          checked.closest('label').classList.add('wrong-choice');
          if (fb) fb.textContent = `오답 (정답: ${answer})`;
        }
        if (det) det.open = true;
      });
      const pct = Math.round((correct / questions.length) * 100);
      if (resultEl) resultEl.textContent = `결과: ${correct} / ${questions.length} 정답 (${pct}%) · 오답 ${wrong} · 미선택 ${unanswered}`;
      syncAnswerBtn();
    });

    resetBtn?.addEventListener('click', () => {
      questions.forEach(q => {
        clearState(q);
        q.querySelectorAll('input[type="radio"]').forEach(r => (r.checked = false));
        const det = q.querySelector('details');
        if (det) det.open = false;
      });
      if (resultEl) resultEl.textContent = '';
      syncAnswerBtn();
    });
  }

  function scrollToAnchor(anchor) {
    if (!anchor) {
      window.scrollTo({ top: 0 });
      return;
    }
    requestAnimationFrame(() => {
      document.getElementById(anchor)?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
  }

  // ---------- 라우터 ----------
  async function route() {
    if (!curriculum) return;
    const raw = location.hash.replace(/^#\/?/, '');
    const parts = raw ? raw.split('/').filter(Boolean) : [];

    if (parts.length === 0) return renderHome();
    if (parts[0] === 'schedule') return renderSchedule(parts[1] || null);

    const stage = curriculum.stages.find(s => s.id === parts[0]);
    if (!stage) return renderHome();

    if (parts.length === 1) return renderStageOverview(stage);

    const allSubjects = stage.periods.flatMap(p => p.subjects || []);
    const sub = allSubjects.find(s => s.slug === parts[1]);
    if (!sub) return renderStageOverview(stage);

    return renderSubject(stage, sub, parts[2] || null);
  }

  // ---------- 시작 ----------
  async function init() {
    try {
      const res = await fetch('curriculum.json');
      if (!res.ok) throw new Error('curriculum.json 로드 실패');
      curriculum = await res.json();
      siteTitleEl.innerHTML = `${curriculum.siteTitle} <small>${curriculum.major}</small>`;
      footerEl.textContent = curriculum.footer || '';
      window.addEventListener('hashchange', route);
      await route();
    } catch (err) {
      mainEl.innerHTML = `
        <h2>데이터를 불러올 수 없습니다</h2>
        <p class="muted">로컬에서 <code>file://</code>로 직접 열면 브라우저 보안 정책으로 JSON 로드가 차단됩니다.<br>
        GitHub Pages에 올리거나, 로컬에서는 VS Code <strong>Live Server</strong> 또는 <code>python -m http.server</code>로 열어 주세요.</p>
      `;
      console.error(err);
    }
  }

  init();
})();
(() => {
  const query = new URLSearchParams(location.search);
  if (query.get('theme') !== 'tongxing' && !document.documentElement.hasAttribute('data-theme')) return;
  document.documentElement.dataset.theme = 'tongxing';

  const featureIcons = {
    'newspaper': 'policy-note', 'calendar-days': 'exam-calendar',
    'landmark': 'admission-gate', 'chart-no-axes-column': 'score-chart',
  };
  const tagTones = {
    '官方来源':'official','本机样例':'local','联调演示':'demo',
    '演示数据':'demo','来源暂缺':'missing','待公布':'missing','暂无记录':'missing',
  };

  function refreshDesign(parent) {
    for (const [original, icon] of Object.entries(featureIcons)) {
      for (const image of parent.querySelectorAll('img[src="ui-icons/' + original + '.svg"]')) {
        image.src = 'ui-icons/' + icon + '.svg';
      }
    }
    for (const tag of parent.querySelectorAll('.tag:not([data-tone])')) {
      const tone = tagTones[tag.textContent.trim()];
      if (tone) tag.dataset.tone = tone;
    }
    for (const link of parent.querySelectorAll('a[href^="ui-"]')) {
      const relative = link.getAttribute('href');
      if (!relative || relative.includes('theme=tongxing') || relative.startsWith('ui-operations') || relative.startsWith('ui-theme.html')) continue;
      const destination = new URL(relative, location.href);
      destination.searchParams.set('theme', 'tongxing');
      if (query.get('text') === '200') destination.searchParams.set('text', '200');
      link.setAttribute('href', relative.split(/[?#]/)[0] + destination.search + destination.hash);
    }
  }

  document.addEventListener('DOMContentLoaded', () => {
    refreshDesign(document);
    const schoolFilter = document.querySelector('#school-filter');
    const schoolYear = document.querySelector('#school-year');
    if (schoolFilter && schoolYear) {
      const saved = history.state?.schoolDirectory;
      if (saved) {
        schoolFilter.value = saved.query;
        schoolYear.value = saved.year;
        schoolFilter.dispatchEvent(new Event('input'));
        requestAnimationFrame(() => window.scrollTo(0, saved.top));
      }
      window.addEventListener('pagehide', () => {
        history.replaceState({...history.state,schoolDirectory:{
          query:schoolFilter.value,year:schoolYear.value,top:scrollY,
        }}, '');
      });
    }
    const sections = ['#score-result','#plan-shisu','#plan-states'];
    for (const selector of sections) {
      const section = document.querySelector(selector);
      if (section) new MutationObserver(() => refreshDesign(section)).observe(section, {childList:true,subtree:true});
    }
  });

  document.addEventListener('click', event => {
    const open = event.target.closest('[data-back-context]');
    if (!open || !document.referrer) return;
    const previous = new URL(document.referrer);
    if (!previous.pathname.endsWith(open.dataset.backContext) || previous.origin !== location.origin) return;
    event.preventDefault();
    history.back();
  });
})();


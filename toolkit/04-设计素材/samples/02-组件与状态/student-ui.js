const params = new URLSearchParams(location.search);
const screen = document.body.dataset.screen;

if (params.get('text') === '200') document.documentElement.dataset.type = 'large';

const navigation = document.querySelector('.nav');
if (navigation) {
  const wide = matchMedia('(min-width: 52em)');
  function placeNavigation() {
    const desktop = wide.matches && document.documentElement.dataset.type !== 'large';
    if (desktop) document.querySelector('.mast').append(navigation);
    else document.body.append(navigation);
  }
  wide.addEventListener('change', placeNavigation);
  placeNavigation();
}

// The disclosure lets long options and the current selection wrap at 200%.
for (const select of document.querySelectorAll('[data-wrap-options]')) {
  const label = select.closest('label');
  const field = document.createElement('div');
  field.className = 'field';
  field.hidden = label.hidden;
  field.id = label.id;
  label.removeAttribute('id');
  const caption = document.createElement('span');
  caption.id = select.id + '-caption';
  caption.textContent = label.firstChild.textContent.trim();
  const picker = document.createElement('details');
  picker.className = 'wrap-select';
  const summary = document.createElement('summary');
  summary.id = select.id + '-summary';
  picker.append(summary);
  summary.setAttribute('aria-labelledby', caption.id + ' ' + summary.id);
  const buttons = [...select.options].map(option => {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'option';
    button.textContent = option.textContent;
    button.addEventListener('click', () => {
      select.value = option.value;
      select.dispatchEvent(new Event('change'));
      picker.open = false;
      summary.focus();
    });
    picker.append(button);
    return button;
  });
  function updateSelection() {
    summary.textContent = select.selectedOptions[0].textContent;
    buttons.forEach((button, index) => button.setAttribute('aria-pressed', String(index === select.selectedIndex)));
  }
  select.addEventListener('change', updateSelection);
  picker.addEventListener('keydown', event => {
    if (event.key !== 'Escape' || !picker.open) return;
    picker.open = false;
    summary.focus();
  });
  label.before(field);
  field.append(caption, picker, select);
  select.hidden = true;
  label.remove();
  updateSelection();
}

const typeToggle = document.querySelector('[data-toggle-type]');
typeToggle?.addEventListener('click', () => {
  const active = document.documentElement.dataset.type !== 'large';
  document.documentElement.dataset.type = active ? 'large' : '';
  typeToggle.setAttribute('aria-pressed', String(active));
});

document.addEventListener('click', async event => {
  const control = event.target.closest('[data-copy]');
  if (!control) return;
  const link = control.dataset.copy;
  const status = (control.closest('[data-source]') ?? document).querySelector('[data-copy-feedback]');
  status.hidden = false;
  try {
    await navigator.clipboard.writeText(link);
    status.textContent = '已复制原文链接';
  } catch {
    status.textContent = '请选中并复制链接：' + link;
  }
});

if (screen === 'policy') {
  const articles = [...document.querySelectorAll('[data-article]')];
  const active = articles.find(article => article.dataset.article === params.get('article')) ?? articles[0];
  for (const article of articles) article.hidden = article !== active;
  document.title = active.querySelector('h1').textContent + ' · 春考生';
}

if (screen === 'schools') {
  const year = document.querySelector('#school-year');
  const filter = document.querySelector('#school-filter');
  const items = [...document.querySelectorAll('[data-school]')];
  const count = document.querySelector('#school-count');
  function filterSchools() {
    const current = year.value === '2027';
    let total = 0;
    for (const item of items) {
      const matches = current && item.dataset.school.includes(filter.value.trim());
      item.hidden = !matches;
      if (matches) total += 1;
    }
    count.textContent = total + ' 所院校';
    document.querySelector('#school-list').hidden = total === 0;
    document.querySelector('#school-empty').hidden = !current || total > 0;
    document.querySelector('#school-history').hidden = current;
  }
  year.addEventListener('change', filterSchools);
  filter.addEventListener('input', filterSchools);
  document.querySelector('#school-reset').addEventListener('click', () => {
    filter.value = '';
    filterSchools();
    filter.focus();
  });
  filterSchools();
}

if (screen === 'charter') {
  document.addEventListener('DOMContentLoaded', () => {
    const school = params.get('school');
    if (!Object.hasOwn(charterLinks, school)) return;
    document.querySelector('#school-name').textContent = school;
    document.querySelector('#charter-link').href = charterLinks[school];
    if (school === '上海外国语大学') {
      document.querySelector('#plan-missing').hidden = true;
      document.querySelector('#plan-shisu').hidden = false;
    }
    document.title = school + ' · 春考生';
  });
}

(() => {
const post = m => window.webkit.messageHandlers.chineur.postMessage(m);
try {
  const list = JSON.parse(document.getElementById('__NEXT_DATA__').textContent).props.pageProps.searchData.ads || [];
  post({page: location.href, ads: list.map(a => ({
    id: String(a.list_id), titre: a.subject, prix: a.price_cents ? a.price_cents / 100 : (a.price || [0])[0],
    url: a.url, date: a.first_publication_date, ville: (a.location || {}).city || '',
    image: (a.images || {}).thumb_url || '', vendeur: (a.owner || {}).user_id || '',
    livraison: (a.attributes || []).some(x => x.key === 'shippable' && x.value === 'true')
  })).filter(a => a.prix > 0)});
} catch (e) {}
const id = (location.pathname.match(/\/(\d{6,})/) || [])[1];
if (id) [1500, 4000, 8000].forEach(t => setTimeout(() => {
  const m = document.body.innerText.match(/(?:répond|réponse)[^\n]{0,60}?(\d+\s*(?:min\w*|heures?|h\b|jours?)|une heure|un jour)/i);
  if (m) post({id, reponse: m[0]});
}, t));
})();

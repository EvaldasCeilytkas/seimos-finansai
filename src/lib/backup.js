export const keys = ['transactions','assets','budgets','financialAccounts','netWorthHistory','investmentHistory','operationTemplates'];
export const emptyState = () => Object.fromEntries(keys.map(k => [k, []]));
const obj = x => x !== null && typeof x === 'object' && !Array.isArray(x);
const num = x => typeof x === 'number' && Number.isFinite(x);
const str = x => typeof x === 'string' && x.trim().length > 0;
const month = x => typeof x === 'string' && /^\d{4}-(0[1-9]|1[0-2])$/.test(x);
const date = x => typeof x === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(x) && Number.isFinite(Date.parse(x)) && new Date(x).toISOString().slice(0,10) === x;
export function validateBackup(doc) {
  if (!obj(doc) || doc.format !== 'seimos-finansai' || doc.version !== 1 || !obj(doc.payload)) throw Error('Neatpažintas atsarginės kopijos formatas.');
  const p = {...doc.payload, operationTemplates: doc.payload.operationTemplates ?? []};
  for (const k of keys) {
    if (!Array.isArray(p[k])) throw Error(`Trūksta sąrašo: ${k}`);
    const ids = new Set();
    for (const r of p[k]) {
      if (!obj(r) || !(str(r.id) || num(r.id)) || ids.has(String(r.id))) throw Error(`Netinkamas arba pasikartojantis ID: ${k}`);
      ids.add(String(r.id));
      const valid = k === 'operationTemplates' ? date(r.nextDate) && ['none','weekly','monthly','yearly'].includes(r.frequency) && Number.isInteger(r.day) && r.day >= 1 && r.day <= 31 && ['income','expense','transfer','investment'].includes(r.type) && num(r.amount) && r.amount > 0 && str(r.description) : k === 'transactions' ? date(r.date) && ['income','expense','transfer','investment'].includes(r.type) && num(r.amount) && r.amount > 0 && str(r.description) : k === 'assets' ? str(r.name) && str(r.type) && num(r.amount) : k === 'budgets' ? month(r.monthKey) && str(r.category) && num(r.amount) : k === 'financialAccounts' ? str(r.name) && num(r.openingBalance) && typeof r.active === 'boolean' : k === 'netWorthHistory' ? month(r.monthKey) && ['financialAccounts','investments','liabilities'].every(f => num(r[f])) && (num(r.deposits) || num(r.otherAssets)) : month(r.monthKey) && (num(r.value) || (num(r.evaldas) && num(r.rima)));
      if (!valid) throw Error(`Netinkamas įrašas: ${k}, ID ${r.id}`);
      for (const [field,value] of Object.entries(r)) if (value !== null && !['string','number','boolean'].includes(typeof value)) throw Error(`Netinkamas laukas: ${k}.${field}`);
    }
  }
  return Object.fromEntries(keys.map(k => [k,p[k]]));
}
export function downloadBackup(payload, prefix='seimos-finansai') {
  const now = new Date().toISOString();
  const blob = new Blob([JSON.stringify({format:'seimos-finansai',version:1,createdAt:now,payload},null,2)],{type:'application/json'});
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a'); a.href=url; a.download=`${prefix}-${now.replace(/[:.]/g,'-')}.json`; document.body.append(a); a.click(); a.remove(); setTimeout(()=>URL.revokeObjectURL(url),1000);
}

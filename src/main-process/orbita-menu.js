const labels = require('./orbita-es.json');

// Translate after packages have merged their contributions by English label.
module.exports = function localize(items) {
  return items.map(item => {
    const copy = { ...item };
    if (typeof item.label === 'string' && !item.id?.startsWith('recent-')) {
      const key = item.label.replace(/^&/, '');
      if (Object.hasOwn(labels, key)) copy.label = labels[key];
    }
    if (Array.isArray(item.submenu)) copy.submenu = localize(item.submenu);
    return copy;
  });
};

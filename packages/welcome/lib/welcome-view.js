/** @babel */
/** @jsx etch.dom */

import etch from 'etch';
import path from 'path';
import { pathToFileURL } from 'url';

export default class WelcomeView {
  constructor(props) {
    this.props = props;
    etch.initialize(this);
  }

  update() {}

  serialize() {
    return {
      deserializer: 'WelcomeView',
      uri: this.props.uri
    };
  }

  render() {
    const icon = pathToFileURL(path.join(atom.getLoadSettings().resourcePath, 'resources', 'orbita.png')).href;
    const run = name => atom.commands.dispatch(atom.views.getView(atom.workspace), name);
    return (
      <div className="orbita-start">
        <main>
          <img src={icon} width="94" height="94" alt="" />
          <h1>Órbita</h1>
          <p>Abre una carpeta para explorar tu proyecto o empieza con un archivo vacío.</p>
          <button onclick={() => run('application:open')}><span className="icon icon-file-directory">Abrir archivo o carpeta…</span><kbd>⌘ O</kbd></button>
          <button onclick={() => run('application:new-file')}><span className="icon icon-file-add">Nuevo archivo</span><kbd>⌘ N</kbd></button>
          <button onclick={() => run('application:show-settings')}><span className="icon icon-settings">Preferencias</span><kbd>⌘ ,</kbd></button>
          <aside>Usa <kbd>⌘ P</kbd> para buscar archivos y <kbd>⇧ ⌘ P</kbd> para encontrar comandos.</aside>
          <label><input className="input-checkbox" type="checkbox" checked={atom.config.get('welcome.showOnStartup')}
            onchange={event => atom.config.set('welcome.showOnStartup', event.target.checked)} /> Mostrar al iniciar</label>
          <footer>Basado en <a href="https://pulsar-edit.dev/">Pulsar</a></footer>
        </main>
      </div>
    );
  }

  getURI() {
    return this.props.uri;
  }

  getTitle() {
    return 'Inicio';
  }

  isEqual(other) {
    return other instanceof WelcomeView;
  }
}

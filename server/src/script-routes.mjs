import { createScript, deleteScriptDraft, publishScript, renameScript, reopenScript, restoreScript, saveScriptOps, scriptChanges, scriptEditions, scriptSource, scriptVersion, startScript, takeOverScript } from './script-source.mjs';
import { openWorkingCopy, releaseScenes, shareStory, sharedStories, sharedStory, storyShares } from './story-access.mjs';
import { finishRemark, removeRemark, storyRemarks, writeRemark } from './story-remarks.mjs';

/** The largest batch of changes: a whole play pasted at once (2,000 lines are about 1 MB). */
export const scriptOpsMaxBytes = 8 * 1024 * 1024;
export const isScriptOps = route => /^\/productions\/[^/]+\/script\/ops$/.test(route);

/** An id out of a path; one that cannot be read is none that exists. */
const plain = text => { try { return decodeURIComponent(text); } catch { return ''; } };

/** Answers the routes of the script editor (docs/script-editor.md); undefined for any other. */
export async function scriptRoute({ theater, scriptService, uid, method, route, query, body }) {
  if (route === '/scripts' && method === 'POST') return createScript(theater, uid, body);
  // Apps from before the scenes do not know what to do with them.
  const withScenes = query?.get('scenes') === '1';
  if (route === '/stories' && method === 'GET') return sharedStories(theater, uid, { withScenes });
  const [, storyOf, of = ''] = route.match(/^\/productions\/([^/]+)\/story(?:\/(.+))?$/) ?? [];
  if (storyOf) {
    const [, remark, done] = of.match(/^remarks\/([^/]+)(\/done)?$/) ?? [];
    if (remark) return method === 'DELETE' && !done ? removeRemark(theater, uid, storyOf, plain(remark)) : method === 'PUT' && done ? finishRemark(theater, uid, storyOf, plain(remark), body) : undefined;
    switch (`${method} ${of}`) {
      case 'GET ': return sharedStory(theater, uid, storyOf, { withScenes });
      case 'GET shares': return storyShares(theater, uid, storyOf);
      case 'PUT shares': return shareStory(theater, uid, storyOf, body);
      case 'POST scenes/release': return releaseScenes(theater, uid, storyOf, body);
      case 'GET remarks': return storyRemarks(theater, uid, storyOf);
      case 'POST remarks': return writeRemark(theater, uid, storyOf, body);
      default: return undefined;
    }
  }
  const [, id, what, version] = route.match(/^\/productions\/([^/]+)\/script\/([a-z]+)(?:\/(\d{1,9}))?$/) ?? [];
  if (!id) return undefined;
  if (version !== undefined) {
    if (method !== 'GET') return undefined;
    if (what === 'editions') return scriptVersion(theater, uid, id, { edition: Number(version) });
    return what === 'backups' ? scriptVersion(theater, uid, id, { backup: Number(version) }) : undefined;
  }
  switch (`${method} ${what}`) {
    case 'POST start': return startScript(theater, uid, id);
    case 'PUT title': return renameScript(theater, uid, id, body);
    case 'DELETE draft': return deleteScriptDraft(theater, uid, id, body);
    case 'GET source': return scriptSource(theater, uid, id);
    case 'POST ops': return saveScriptOps(theater, uid, id, body);
    case 'GET changes': return scriptChanges(theater, uid, id, { since: query.get('since'), editing: query.get('editing') });
    case 'POST publish': return publishScript(theater, uid, id, body);
    case 'GET editions': return scriptEditions(theater, uid, id);
    case 'POST restore': return restoreScript(theater, uid, id, body);
    case 'PUT access': return openWorkingCopy(theater, uid, id, body);
    case 'POST reopen': return reopenScript(theater, uid, id);
    case 'POST takeover': return takeOverScript(theater, uid, id, scriptService);
  }
  return undefined;
}

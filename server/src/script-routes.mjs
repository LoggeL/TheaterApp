import { createScript, deleteScriptDraft, publishScript, restoreScript, saveScriptOps, scriptChanges, scriptEditions, scriptSource, scriptVersion, startScript, takeOverScript } from './script-source.mjs';
import { shareStory, sharedStories, sharedStory, storyShares } from './story-access.mjs';

/** The largest batch of changes: a whole play pasted at once (2,000 lines are about 1 MB). */
export const scriptOpsMaxBytes = 8 * 1024 * 1024;
export const isScriptOps = route => /^\/productions\/[^/]+\/script\/ops$/.test(route);

/** Answers the routes of the script editor (docs/script-editor.md); undefined for any other. */
export async function scriptRoute({ theater, scriptService, uid, method, route, query, body }) {
  if (route === '/scripts' && method === 'POST') return createScript(theater, uid, body);
  if (route === '/stories' && method === 'GET') return sharedStories(theater, uid);
  const [, storyOf, shares] = route.match(/^\/productions\/([^/]+)\/story(\/shares)?$/) ?? [];
  if (storyOf && method === 'GET') return shares ? storyShares(theater, uid, storyOf) : sharedStory(theater, uid, storyOf);
  if (storyOf && shares && method === 'PUT') return shareStory(theater, uid, storyOf, body);
  const [, id, what, version] = route.match(/^\/productions\/([^/]+)\/script\/([a-z]+)(?:\/(\d{1,9}))?$/) ?? [];
  if (!id) return undefined;
  if (version !== undefined) {
    if (method !== 'GET') return undefined;
    if (what === 'editions') return scriptVersion(theater, uid, id, { edition: Number(version) });
    return what === 'backups' ? scriptVersion(theater, uid, id, { backup: Number(version) }) : undefined;
  }
  switch (`${method} ${what}`) {
    case 'POST start': return startScript(theater, uid, id);
    case 'DELETE draft': return deleteScriptDraft(theater, uid, id, body);
    case 'GET source': return scriptSource(theater, uid, id);
    case 'POST ops': return saveScriptOps(theater, uid, id, body);
    case 'GET changes': return scriptChanges(theater, uid, id, { since: query.get('since'), editing: query.get('editing') });
    case 'POST publish': return publishScript(theater, uid, id, body);
    case 'GET editions': return scriptEditions(theater, uid, id);
    case 'POST restore': return restoreScript(theater, uid, id, body);
    case 'POST takeover': return takeOverScript(theater, uid, id, scriptService);
  }
  return undefined;
}

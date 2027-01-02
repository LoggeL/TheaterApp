import { createScript, deleteScriptDraft, publishScenes, publishScript, renameScript, reopenScript, restoreScript, saveScriptOps, scriptChanges, scriptEditions, scriptSource, scriptVersion, startScript, takeOverScript } from './script-source.mjs';
import { notShared, shareStory, sharedStories, sharedStory, storyShares } from './story-access.mjs';
import { SceneStructure } from './scene-structure.mjs';
import { StoryAi } from './story-ai.mjs';
import { finishRemark, removeRemark, storyRemarks, writeRemark } from './story-remarks.mjs';

/** The largest batch of changes: a whole play pasted at once (2,000 lines are about 1 MB). */
export const scriptOpsMaxBytes = 8 * 1024 * 1024;
export const isScriptOps = route => /^\/productions\/[^/]+\/script\/ops$/.test(route);

/** An id out of a path; one that cannot be read is none that exists. */
const plain = text => { try { return decodeURIComponent(text); } catch { return ''; } };

/** For a theater without a worker: nothing can be put into lines or analyzed there. */
const nobody = new SceneStructure();
const noAi = new StoryAi();

/** Answers the routes of the script editor (docs/script-editor.md); undefined for any other. */
export async function scriptRoute({ theater, scriptService, structure = nobody, storyAi = noAi, uid, method, route, query, body }) {
  if (route === '/scripts' && method === 'POST') return createScript(theater, uid, body);
  // Apps up to 0.21.1 ask for areas of a story and do not know what to do with scenes.
  const forScenes = query?.get('scenes') === '1';
  if (route === '/stories' && method === 'GET') { theater.account(uid); return forScenes ? sharedStories(theater, uid) : { stories: [] }; }
  const [, storyOf, of = ''] = route.match(/^\/productions\/([^/]+)\/story(?:\/(.+))?$/) ?? [];
  if (storyOf) {
    const [, remark, done] = of.match(/^remarks\/([^/]+)(\/done)?$/) ?? [];
    if (remark) return method === 'DELETE' && !done ? removeRemark(theater, uid, storyOf, plain(remark)) : method === 'PUT' && done ? finishRemark(theater, uid, storyOf, plain(remark), body) : undefined;
    switch (`${method} ${of}`) {
      case 'GET ': theater.account(uid); return forScenes ? sharedStory(theater, uid, storyOf) : notShared();
      case 'GET shares': return storyShares(theater, uid, storyOf);
      case 'PUT shares': return shareStory(theater, uid, storyOf, body);
      case 'GET remarks': return storyRemarks(theater, uid, storyOf);
      case 'POST remarks': return writeRemark(theater, uid, storyOf, body);
      default: return undefined;
    }
  }
  const [, sceneOf, job] = route.match(/^\/productions\/([^/]+)\/script\/structure\/([a-z0-9]{1,40})$/) ?? [];
  if (job) return method === 'GET' ? structure.look(theater, uid, sceneOf, job) : method === 'DELETE' ? structure.cancel(theater, uid, sceneOf, job) : undefined;
  const [, aiLastOf] = route.match(/^\/productions\/([^/]+)\/script\/ai\/last$/) ?? [];
  if (aiLastOf) return method === 'GET' ? storyAi.last(theater, uid, aiLastOf, { action: query.get('action'), sceneId: query.get('sceneId') }) : undefined;
  const [, aiJobOf, aiJob] = route.match(/^\/productions\/([^/]+)\/script\/ai\/jobs\/([a-z0-9]{1,40})$/) ?? [];
  if (aiJob) return method === 'GET' ? storyAi.look(theater, uid, aiJobOf, aiJob) : method === 'DELETE' ? storyAi.cancel(theater, uid, aiJobOf, aiJob) : undefined;
  // Whose story it is hears whether a scene could be put into lines or KI-Hilfe run right now; nobody else can do it.
  const told = answer => answer.story.owner ? { ...answer, structure: structure.available, ai: storyAi.available } : answer;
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
    case 'GET source': return told(scriptSource(theater, uid, id));
    case 'POST ops': return saveScriptOps(theater, uid, id, body);
    case 'GET changes': return told(scriptChanges(theater, uid, id, { since: query.get('since'), editing: query.get('editing') }));
    case 'POST structure': return structure.begin(theater, uid, id, body);
    case 'GET ai': return storyAi.overview(theater, uid, id);
    case 'POST ai': return storyAi.begin(theater, uid, id, body);
    case 'POST publish': return publishScript(theater, uid, id, body);
    case 'POST publishscenes': return publishScenes(theater, uid, id, body);
    case 'GET editions': return scriptEditions(theater, uid, id);
    case 'POST restore': return told(restoreScript(theater, uid, id, body));
    case 'POST reopen': return reopenScript(theater, uid, id);
    case 'POST takeover': return takeOverScript(theater, uid, id, scriptService);
  }
  return undefined;
}

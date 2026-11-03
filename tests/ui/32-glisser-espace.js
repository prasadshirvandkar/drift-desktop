// Plusieurs onglets choisis, emmenés dans un autre Espace : tenus au-dessus de sa pastille,
// l'Espace s'affiche, et ils se lâchent à leur place dans sa liste (comme dans Arc).
const assert = require('node:assert/strict');

module.exports = {
  nom: 'Glisser vers un autre Espace',
  async test(ctx, t) {
    const { shell, jusqua } = ctx;
    const CMD = process.platform === 'darwin' ? 'Meta' : 'Control';
    // L'état de l'Espace affiché (la barre latérale garde une page par Espace pendant les glissements).
    const today = async () => (await ctx.etat()).aujourdhui.map((x) => x.title);
    await ctx.ouvrir('/e', 'Page E');
    for (const c of ['a', 'b', 'c', 'd']) await ctx.ouvrir('/' + c, 'Page ' + c.toUpperCase());
    // Un second Espace, où part Page E ; puis retour au premier.
    const premier = await ctx.principal(({ w }) => w.space.id);
    await ctx.principal(({ w }) => { w.newSpace(); });
    await jusqua(async () => (await ctx.etat()).espaces.length === 2, 'second Espace');
    await jusqua(() => shell.locator('#space-name input.rename').count(), 'champ de nom');
    await shell.locator('#space-name input.rename').press('Escape');
    await jusqua(async () => !(await shell.locator('#space-name input.rename').count()), 'champ de nom refermé');
    const second = await ctx.principal(({ w }) => w.space.id);
    await ctx.principal(({ w }, a) => {
      const sp = w.data.spaces.find((x) => x.id === a.premier);
      const z = sp.today.find((id) => w.data.tabs[id].title === 'Page E');
      w.moveToSpace(z, a.second);
    }, { premier, second });
    const aller = async (id) => {
      await ctx.clic(shell, shell.locator(`#spaces [data-space="${id}"]`));
      await jusqua(async () => (await ctx.principal(({ w }) => w.space.id)) === id, 'Espace affiché');
      await ctx.sleep(500); // fin du glissement de la barre latérale
    };
    await aller(premier);
    await jusqua(async () => (await today()).join() === 'Page D,Page C,Page B,Page A', 'premier Espace affiché');

    await t.verifier('trois onglets tenus au-dessus de la pastille : l’Espace s’affiche, ils se lâchent dans sa liste, dans leur ordre', async () => {
      await ctx.clic(shell, ctx.ligne('Page D', '#today'));
      await ctx.clic(shell, ctx.ligne('Page C', '#today'), { modifiers: [CMD] });
      await ctx.clic(shell, ctx.ligne('Page B', '#today'), { modifiers: [CMD] });
      await jusqua(async () => (await shell.locator('#sidebar .sel').count()) === 3, 'trois lignes choisies');
      const pastille = shell.locator(`#spaces [data-space="${second}"]`);
      await ctx.glisser(await ctx.centre(ctx.ligne('Page C', '#today')), () => ctx.centre(pastille), {
        pause: 900, // plus que le délai de bascule
        avantLacher: async () => {
          await jusqua(async () => (await ctx.principal(({ w }) => w.space.id)) === second, 'second Espace affiché pendant le glisser');
          const cible = await ctx.centre(ctx.ligne('Page E', '#today'), 0.5, 0.2);
          await shell.mouse.move(cible.x, cible.y, { steps: 8 });
          await ctx.sleep(250);
        },
      });
      await jusqua(async () => (await today()).join() === 'Page D,Page C,Page B,Page E', 'les trois au-dessus de Page E');
      await aller(premier);
      await jusqua(async () => (await today()).join() === 'Page A', 'il ne reste que Page A dans le premier');
    });

    await t.verifier('une pastille seulement survolée (sans s’y arrêter) ne change pas d’Espace', async () => {
      const pastille = shell.locator(`#spaces [data-space="${second}"]`);
      await ctx.glisser(await ctx.centre(ctx.ligne('Page A', '#today')), () => ctx.centre(pastille), {
        pause: 100,
        avantLacher: async () => { const c = await ctx.centre(ctx.ligne('Page A', '#today')); await shell.mouse.move(c.x, c.y, { steps: 4 }); await ctx.sleep(700); },
      });
      assert.equal(await ctx.principal(({ w }) => w.space.id), premier);
    });
  },
};

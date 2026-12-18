# Amigo secreto "O Porco Morreu" (`/amigo-secreto/`)

Brincadeira de família, de carona no mesmo site e no mesmo projeto do Supabase. Página estática (`public/amigo-secreto/index.html`, sem build, sem login).

- **Família:** `https://henriqueklock.github.io/casamento-babys/amigo-secreto/?g=<código>`. Cada pessoa entra com nome e senha; depois do sorteio, no mesmo link, escolhe o nome, digita a senha e vê quem tirou.
- **Organizador:** o mesmo link com `&org=<chave>`. O aparelho guarda a chave e tira do endereço. Sorteia (mínimo 3), remove gente durante as inscrições e reabre depois do sorteio.
- **Ninguém vê quem tirou quem, nem pelo banco:** o navegador cria um par de chaves RSA, tranca a privada com a senha (PBKDF2 + AES-GCM) e só manda o que está trancado. O sorteio (no aparelho do organizador, ciclo único, ninguém tira a si mesmo) tranca cada nome com a chave pública de quem tirou. A senha nunca sai do aparelho.
- **Banco:** schema `amigo_secreto` (fora da API) com `grupos`, `participantes`, `resultados`. Só as funções `as_*` em `public` mexem nele: `as_estado`, `as_entrar`, `as_meu_resultado` (código do grupo) e `as_organizar`, `as_sortear`, `as_reabrir`, `as_remover` (chave do organizador, guardada só como hash).
- Grupos novos se criam no banco (código e chave nunca entram no repositório):
  `insert into amigo_secreto.grupos (codigo, nome, org_hash) values ('<12 letras/números>', 'Família', encode(extensions.digest('<chave>', 'sha256'), 'hex'));`

Regras do banco: `supabase/tests/amigo_secreto.sql`. A única linha mexida no app do casamento é a do `vite.config.ts` que impede o service worker dele de abrir no lugar desta página.

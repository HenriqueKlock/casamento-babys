-- Amigo secreto "O Porco Morreu" (página /amigo-secreto/). Cada pessoa entra pelo link do grupo com nome e senha;
-- o organizador, com o link dele, faz o sorteio. A senha nunca chega ao banco: o navegador cria um par de chaves,
-- tranca a chave privada com a senha e o sorteio tranca cada resultado com a chave pública da pessoa.
-- Nem quem abre o banco consegue ver quem tirou quem.
-- As tabelas ficam num schema que a API não expõe; o único caminho são as funções as_* abaixo, sem login.

create schema if not exists amigo_secreto;
revoke all on schema amigo_secreto from public, anon, authenticated;

create table amigo_secreto.grupos (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique check (codigo ~ '^[a-z0-9]{8,40}$'),
  nome text not null check (char_length(nome) between 1 and 60),
  org_hash text not null,
  fase text not null default 'inscricao' check (fase in ('inscricao', 'sorteado')),
  rodada uuid,
  max_pessoas int not null default 60 check (max_pessoas between 3 and 200),
  criado_em timestamptz not null default now(),
  sorteado_em timestamptz
);

create table amigo_secreto.participantes (
  id uuid primary key default gen_random_uuid(),
  grupo_id uuid not null references amigo_secreto.grupos on delete cascade,
  nome text not null check (char_length(nome) between 2 and 40),
  chave_publica text not null check (char_length(chave_publica) between 100 and 1000),
  chave_privada text not null check (char_length(chave_privada) between 100 and 3000),
  sal text not null check (char_length(sal) between 8 and 100),
  iv text not null check (char_length(iv) between 8 and 100),
  criado_em timestamptz not null default now()
);
create unique index participantes_nome_unico on amigo_secreto.participantes (grupo_id, lower(nome));

create table amigo_secreto.resultados (
  participante_id uuid primary key references amigo_secreto.participantes on delete cascade,
  grupo_id uuid not null references amigo_secreto.grupos on delete cascade,
  rodada uuid not null,
  cifrado text not null check (char_length(cifrado) between 100 and 1000)
);
create index on amigo_secreto.resultados (grupo_id);

alter table amigo_secreto.grupos enable row level security;
alter table amigo_secreto.participantes enable row level security;
alter table amigo_secreto.resultados enable row level security;

-- ---------- funções internas ----------

create function amigo_secreto.grupo_org(p_codigo text, p_org text)
returns amigo_secreto.grupos
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos;
begin
  select * into g from amigo_secreto.grupos where codigo = lower(btrim(p_codigo)) for update;
  if g.id is null or p_org is null
     or g.org_hash <> encode(extensions.digest(p_org, 'sha256'), 'hex') then
    raise exception 'organizador_invalido';
  end if;
  return g;
end $$;
revoke all on function amigo_secreto.grupo_org(text, text) from public, anon, authenticated;

-- ---------- quem tem o link do grupo ----------

-- Nome do grupo, fase e lista de nomes. Código inventado: null.
create function public.as_estado(p_codigo text)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'nome', g.nome, 'fase', g.fase, 'rodada', g.rodada,
    'pessoas', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.nome) order by p.criado_em)
                         from amigo_secreto.participantes p where p.grupo_id = g.id), '[]'::jsonb))
  from amigo_secreto.grupos g where g.codigo = lower(btrim(p_codigo));
$$;

create function public.as_entrar(p_codigo text, p_nome text, p_chave_publica text, p_chave_privada text, p_sal text, p_iv text)
returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos; v_nome text; v_id uuid;
begin
  select * into g from amigo_secreto.grupos where codigo = lower(btrim(p_codigo)) for update;
  if g.id is null then raise exception 'grupo_invalido'; end if;
  if g.fase <> 'inscricao' then raise exception 'sorteio_feito'; end if;
  v_nome := regexp_replace(btrim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  if char_length(v_nome) not between 2 and 40 then raise exception 'nome_invalido'; end if;
  if exists (select 1 from amigo_secreto.participantes where grupo_id = g.id and lower(nome) = lower(v_nome)) then
    raise exception 'nome_repetido';
  end if;
  if (select count(*) from amigo_secreto.participantes where grupo_id = g.id) >= g.max_pessoas then
    raise exception 'grupo_cheio';
  end if;
  insert into amigo_secreto.participantes (grupo_id, nome, chave_publica, chave_privada, sal, iv)
  values (g.id, v_nome, p_chave_publica, p_chave_privada, p_sal, p_iv)
  returning id into v_id;
  return v_id;
end $$;

-- O que a pessoa precisa para abrir o próprio resultado com a senha (tudo trancado).
create function public.as_meu_resultado(p_codigo text, p_id uuid)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('chave_privada', p.chave_privada, 'sal', p.sal, 'iv', p.iv,
    'cifrado', (select r.cifrado from amigo_secreto.resultados r where r.participante_id = p.id and r.rodada = g.rodada))
  from amigo_secreto.participantes p join amigo_secreto.grupos g on g.id = p.grupo_id
  where g.codigo = lower(btrim(p_codigo)) and p.id = p_id;
$$;

-- ---------- só com o link do organizador ----------

-- Confere a chave do organizador e devolve as chaves públicas para o sorteio.
create function public.as_organizar(p_codigo text, p_org text)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos;
begin
  g := amigo_secreto.grupo_org(p_codigo, p_org);
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.nome, 'chave_publica', p.chave_publica) order by p.criado_em)
                   from amigo_secreto.participantes p where p.grupo_id = g.id), '[]'::jsonb);
end $$;

-- p_pares: [{"id": participante, "cifrado": nome do amigo trancado com a chave pública dele}], um por pessoa.
create function public.as_sortear(p_codigo text, p_org text, p_pares jsonb)
returns void
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos; v_total int; v_ok int; v_rodada uuid := gen_random_uuid();
begin
  g := amigo_secreto.grupo_org(p_codigo, p_org);
  if g.fase <> 'inscricao' then raise exception 'sorteio_feito'; end if;
  select count(*) into v_total from amigo_secreto.participantes where grupo_id = g.id;
  if v_total < 3 then raise exception 'poucas_pessoas'; end if;
  if jsonb_typeof(p_pares) <> 'array' or jsonb_array_length(p_pares) <> v_total then raise exception 'lista_mudou'; end if;
  select count(distinct p.id) into v_ok
  from jsonb_array_elements(p_pares) e
  join amigo_secreto.participantes p on p.grupo_id = g.id and p.id::text = e->>'id'
  where char_length(coalesce(e->>'cifrado', '')) between 100 and 1000;
  if v_ok <> v_total then raise exception 'lista_mudou'; end if;
  delete from amigo_secreto.resultados where grupo_id = g.id;
  insert into amigo_secreto.resultados (participante_id, grupo_id, rodada, cifrado)
  select (e->>'id')::uuid, g.id, v_rodada, e->>'cifrado' from jsonb_array_elements(p_pares) e;
  update amigo_secreto.grupos set fase = 'sorteado', rodada = v_rodada, sorteado_em = now() where id = g.id;
end $$;

create function public.as_reabrir(p_codigo text, p_org text)
returns void
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos;
begin
  g := amigo_secreto.grupo_org(p_codigo, p_org);
  delete from amigo_secreto.resultados where grupo_id = g.id;
  update amigo_secreto.grupos set fase = 'inscricao', rodada = null, sorteado_em = null where id = g.id;
end $$;

create function public.as_remover(p_codigo text, p_org text, p_id uuid)
returns void
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos;
begin
  g := amigo_secreto.grupo_org(p_codigo, p_org);
  if g.fase <> 'inscricao' then raise exception 'sorteio_feito'; end if;
  delete from amigo_secreto.participantes where grupo_id = g.id and id = p_id;
end $$;

revoke all on function public.as_estado(text), public.as_entrar(text, text, text, text, text, text),
  public.as_meu_resultado(text, uuid), public.as_organizar(text, text), public.as_sortear(text, text, jsonb),
  public.as_reabrir(text, text), public.as_remover(text, text, uuid) from public;
grant execute on function public.as_estado(text), public.as_entrar(text, text, text, text, text, text),
  public.as_meu_resultado(text, uuid), public.as_organizar(text, text), public.as_sortear(text, text, jsonb),
  public.as_reabrir(text, text), public.as_remover(text, text, uuid) to anon, authenticated;

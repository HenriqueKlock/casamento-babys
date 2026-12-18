-- Amigo secreto: na inscrição, a pessoa pode dizer o que quer ganhar (opcional).
-- Aparece para quem tirou a pessoa, junto com o nome. Não revela quem tirou quem.

alter table amigo_secreto.participantes
  add column desejo text check (desejo is null or char_length(desejo) between 1 and 300);

drop function public.as_entrar(text, text, text, text, text, text);
create function public.as_entrar(p_codigo text, p_nome text, p_chave_publica text, p_chave_privada text, p_sal text, p_iv text,
  p_desejo text default null)
returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare g amigo_secreto.grupos; v_nome text; v_desejo text; v_id uuid;
begin
  select * into g from amigo_secreto.grupos where codigo = lower(btrim(p_codigo)) for update;
  if g.id is null then raise exception 'grupo_invalido'; end if;
  if g.fase <> 'inscricao' then raise exception 'sorteio_feito'; end if;
  v_nome := regexp_replace(btrim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  if char_length(v_nome) not between 2 and 40 then raise exception 'nome_invalido'; end if;
  v_desejo := nullif(btrim(coalesce(p_desejo, '')), '');
  if char_length(v_desejo) > 300 then raise exception 'desejo_longo'; end if;
  if exists (select 1 from amigo_secreto.participantes where grupo_id = g.id and lower(nome) = lower(v_nome)) then
    raise exception 'nome_repetido';
  end if;
  if (select count(*) from amigo_secreto.participantes where grupo_id = g.id) >= g.max_pessoas then
    raise exception 'grupo_cheio';
  end if;
  insert into amigo_secreto.participantes (grupo_id, nome, desejo, chave_publica, chave_privada, sal, iv)
  values (g.id, v_nome, v_desejo, p_chave_publica, p_chave_privada, p_sal, p_iv)
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.as_entrar(text, text, text, text, text, text, text) from public;
grant execute on function public.as_entrar(text, text, text, text, text, text, text) to anon, authenticated;

create or replace function public.as_estado(p_codigo text)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'nome', g.nome, 'fase', g.fase, 'rodada', g.rodada,
    'pessoas', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.nome, 'desejo', p.desejo) order by p.criado_em)
                         from amigo_secreto.participantes p where p.grupo_id = g.id), '[]'::jsonb))
  from amigo_secreto.grupos g where g.codigo = lower(btrim(p_codigo));
$$;

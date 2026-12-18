-- Regras do amigo secreto, rodando como anon (como a página). Rodar no SQL do Supabase: termina com o erro
-- de propósito "TESTES OK", que desfaz tudo. Qualquer outro erro = falha.
do $$
declare x text := repeat('a', 150); a uuid; b uuid; c uuid; r jsonb;
begin
  insert into amigo_secreto.grupos (codigo, nome, org_hash) values ('testegrupo01', 'Teste', encode(extensions.digest('org-certa', 'sha256'), 'hex'));
  execute 'set local role anon';
  begin perform count(*) from amigo_secreto.grupos; raise exception 'FALHOU: anon leu tabela'; exception when insufficient_privilege then null; end;
  begin perform public.as_entrar('naoexiste1', 'Ana', x, x, 'saltsalt', 'iviviviv'); raise exception 'FALHOU'; exception when others then if sqlerrm <> 'grupo_invalido' then raise; end if; end;
  a := public.as_entrar('testegrupo01', '  Ana   Paula ', x, x, 'saltsalt', 'iviviviv');
  b := public.as_entrar('testegrupo01', 'Beto', x, x, 'saltsalt', 'iviviviv', '  um livro  ');
  begin perform public.as_entrar('testegrupo01', 'Zeca', x, x, 'saltsalt', 'iviviviv', repeat('z', 301)); raise exception 'FALHOU desejo'; exception when others then if sqlerrm <> 'desejo_longo' then raise; end if; end;
  begin perform public.as_entrar('TESTEGRUPO01', 'ana paula', x, x, 'saltsalt', 'iviviviv'); raise exception 'FALHOU dup'; exception when others then if sqlerrm <> 'nome_repetido' then raise; end if; end;
  begin perform public.as_sortear('testegrupo01', 'org-certa', '[]'); raise exception 'FALHOU poucas'; exception when others then if sqlerrm <> 'poucas_pessoas' then raise; end if; end;
  c := public.as_entrar('testegrupo01', 'Caio', x, x, 'saltsalt', 'iviviviv');
  r := public.as_estado('testegrupo01');
  if r->'pessoas'->0->>'nome' <> 'Ana Paula' or jsonb_array_length(r->'pessoas') <> 3 or (r->'pessoas'->0) ? 'chave_publica' then raise exception 'FALHOU estado %', r; end if;
  if r->'pessoas'->1->>'desejo' <> 'um livro' or r->'pessoas'->0->'desejo' <> 'null'::jsonb then raise exception 'FALHOU desejo %', r; end if;
  begin perform public.as_organizar('testegrupo01', 'org-errada'); raise exception 'FALHOU org'; exception when others then if sqlerrm <> 'organizador_invalido' then raise; end if; end;
  if jsonb_array_length(public.as_organizar('testegrupo01', 'org-certa')) <> 3 then raise exception 'FALHOU organizar'; end if;
  begin perform public.as_sortear('testegrupo01', 'org-certa', jsonb_build_array(jsonb_build_object('id', a, 'cifrado', x), jsonb_build_object('id', a, 'cifrado', x), jsonb_build_object('id', b, 'cifrado', x))); raise exception 'FALHOU repetido'; exception when others then if sqlerrm <> 'lista_mudou' then raise; end if; end;
  perform public.as_sortear('testegrupo01', 'org-certa', jsonb_build_array(jsonb_build_object('id', a, 'cifrado', x), jsonb_build_object('id', b, 'cifrado', x), jsonb_build_object('id', c, 'cifrado', x)));
  if public.as_estado('testegrupo01')->>'fase' <> 'sorteado' then raise exception 'FALHOU fase'; end if;
  if public.as_meu_resultado('testegrupo01', b)->>'cifrado' is null then raise exception 'FALHOU resultado'; end if;
  if public.as_meu_resultado('outrogrupo1', b) is not null then raise exception 'FALHOU vazou'; end if;
  begin perform public.as_entrar('testegrupo01', 'Dani', x, x, 'saltsalt', 'iviviviv'); raise exception 'FALHOU depois'; exception when others then if sqlerrm <> 'sorteio_feito' then raise; end if; end;
  begin perform public.as_remover('testegrupo01', 'org-certa', a); raise exception 'FALHOU remover'; exception when others then if sqlerrm <> 'sorteio_feito' then raise; end if; end;
  perform public.as_reabrir('testegrupo01', 'org-certa');
  if public.as_meu_resultado('testegrupo01', b)->>'cifrado' is not null then raise exception 'FALHOU reabrir'; end if;
  perform public.as_remover('testegrupo01', 'org-certa', a);
  if jsonb_array_length(public.as_estado('testegrupo01')->'pessoas') <> 2 then raise exception 'FALHOU remover2'; end if;
  raise exception 'TESTES OK';
end $$;

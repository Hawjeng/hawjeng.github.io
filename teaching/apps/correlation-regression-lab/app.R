library(shiny)
source("stats.R",encoding="UTF-8",local=TRUE)
source("exercises.R",encoding="UTF-8",local=TRUE)
cases <- jsonlite::fromJSON("data/cases.json",simplifyVector=FALSE)
read_data <- function(file) read.csv(file,fileEncoding="UTF-8-BOM",check.names=FALSE,stringsAsFactors=FALSE)
survey_labels <- c(Zname='星座',學院別='學院',性別='性別',性格='自評人格',社團='課外活動',
 手機='手機品牌',方案='上網方案',Age='年齡',CT='手機遊戲成癮',A1='Facebook 好友數',
 A2='LINE 好友數',A3='LINE 群組數',A4='Instagram 追蹤者數',A5='Instagram 追蹤數',
 B1='玩手遊時間',B2='影片時間',B3='外送次數',B4='搭車次數',B5='電量焦慮',
 出生年='出生年',Iphone='是否為 iPhone',吃到飽='是否吃到飽')
case_data <- function(id) read_data(file.path("data",paste0(id,".csv")))
case_choices <- function(exercise) {
 ids <- names(Filter(function(z)identical(z$exercise,exercise),cases))
 setNames(ids,vapply(cases[ids],function(x)x$title,character(1)))
}
methods <- c('Pearson 積差相關'='cor','點二系列相關'='pb','線性／多元迴歸'='lm','虛擬迴歸'='dummy','多項式迴歸'='poly')
card <- function(...) div(class="card",...)
row_controls <- function(...) div(class="controls",...)
select <- function(...) selectInput(...,selectize=FALSE)
num <- function(x,digits=4){
 x[!is.na(x)&abs(x)<.5*10^-digits]<-0
 sub('[.]$','',sub('0+$','',formatC(x,format='f',digits=digits)))
}
chart_num <- function(x)num(x,3)
checks <- function(expr) tryCatch(expr,error=function(e){
 if(inherits(e,"shiny.silent.error"))stop(e)
 validate(need(FALSE,conditionMessage(e)))
})
file_link<-function(label,name,content,mime){
 encoded<-jsonlite::base64_enc(charToRaw(enc2utf8(paste0(content,'\n'))))
 encoded<-gsub('[\r\n]','',encoded)
 tags$a(class='btn btn-default',download=name,href=paste0('data:',mime,';charset=utf-8;base64,',encoded),label)
}
significance_stars <- function(p){
 ifelse(is.na(p),'',ifelse(p<.001,'***',ifelse(p<.01,'**',ifelse(p<.05,'*',''))))
}
show_table <- function(t,row_class=rep(NA_character_,nrow(t)),cell=function(i,j)t[[j]][i],cell_class=function(i,j)NULL){
 rows<-lapply(seq_len(nrow(t)),function(i){
  cells<-lapply(seq_along(t),function(j)tags$td(class=cell_class(i,j),cell(i,j)))
  tags$tr(class=if(!is.na(row_class[i]))row_class[i],cells)
 })
 div(class='table-scroll',tags$table(
  tags$thead(tags$tr(lapply(names(t),function(name)tags$th(scope='col',name)))),
  tags$tbody(rows)))
}
display_correlation_matrix <- function(analysis){
 d<-analysis$data
 means<-vapply(d,mean,numeric(1))
 sds<-vapply(d,sd,numeric(1))
 correlations<-suppressWarnings(cor(d,method='pearson'))
 format_value<-function(x)ifelse(is.finite(x),sprintf('%.3f',round(x,3)+0),'—')
 df<-nrow(d)-2L
 abs_r<-pmin(abs(correlations),1)
 p_values<-2*pt(abs_r*sqrt(df/((1-abs_r)*(1+abs_r))),df,lower.tail=FALSE)
 indices<-seq_along(d)
 cells<-matrix('',nrow=length(indices),ncol=length(indices))
 lower<-lower.tri(correlations)
 cells[lower]<-format_value(correlations[lower])
 diag(cells)<-'—'
 section<-data.frame(變數=paste0(indices,'. ',unname(analysis$labels[names(d)])),
  Mean=format_value(means),SD=format_value(sds),cells,check.names=FALSE)
 names(section)[-(1:3)]<-as.character(indices)
 stars_at<-function(i,j)if(j>3L && i>j-3L)significance_stars(p_values[i,j-3L]) else ''
 div(class='survey-correlation-export',h4('Pearson 相關係數矩陣'),
  p(paste0('依目前分析的有效樣本計算（n = ',nrow(d),'）。SD 為樣本標準差。')),
  div(class='survey-correlation-table',show_table(section,cell=function(i,j){
   value<-section[[j]][i]
   if(j==1L)return(value)
   tagList(value,tags$sup(class='correlation-stars',stars_at(i,j)))
  },cell_class=function(i,j)if(nzchar(stars_at(i,j)))'significant-correlation')),
  p('雙尾檢定：* p < .05　 ** p < .01　 *** p < .001'),
  tags$button(type='button',class='btn btn-default',onclick='downloadCorrelationMatrix(this)','下載相關矩陣 PNG'))
}
diagnostic_data <- function(a){
 fit<-fit_design(a$data)
 residual<-unname(residuals(fit))
 residual_sd<-sd(residual)
 excel_standardized<-if(residual_sd>0)residual/residual_sd else rep(NA_real_,length(residual))
 external<-suppressWarnings(rstudent(fit))
 df<-df.residual(fit)-1L
 p<-rep(NA_real_,nrow(a$data))
 if(df>0){
  valid<-!is.na(external)
  p[valid]<-2*pt(-abs(external[valid]),df)
 }
 adjusted<-p.adjust(p,method='bonferroni')
 data.frame(編號=a$observation,觀察值=a$data$y,預測值=unname(fitted(fit)),
  殘差=residual,標準化殘差=unname(rstandard(fit)),
  `Excel 標準化殘差`=excel_standardized,
  外部學生化殘差=unname(external),自由度=if(df>0L)df else NA_integer_,
  p=unname(p),校正後p=unname(adjusted),
  顯著異常=ifelse(is.na(adjusted),'—',ifelse(adjusted<.05,'是','否')),check.names=FALSE)
}
cor_inference_plots <- function(t,df,r,ci){
 cv<-qt(.975,df)
 # Position t values on the r scale so the observed marker aligns with r.
 t_to_r<-function(x)x/sqrt(x^2+df)
 limit<-max(abs(c(ci,r)),t_to_r(max(5,cv+.5))) * 1.10
 rx<-function(x)210+180*x/limit
 tx<-function(x)rx(t_to_r(x))
 curve_limit<-min(limit,.9999)
 edge<-curve_limit*sqrt(df/(1-curve_limit^2))
 ty<-function(x)110-75*dt(x,df)/dt(0,df)
 density_path<-function(from,to){
  r_positions<-seq(t_to_r(from),t_to_r(to),length.out=180)
  x<-r_positions*sqrt(df/(1-r_positions^2))
  paste(sprintf('%.2f,%.2f',tx(x),ty(x)),collapse='L')
 }
 tail_path<-function(from,to)sprintf('M%.2f,110L%sV110Z',tx(from),density_path(from,to))
 marker<-rx(r)
 ticks<-pretty(c(-limit,limit),n=4)
 ticks<-ticks[abs(ticks)<=min(limit,1)+1e-8]
 axis_text<-function(x,y,label)tags$text(x=x,y=y,`text-anchor`='middle',label)
 div(
  tags$svg(viewBox='0 0 420 144',style='display:block',width='100%',role='img',
   `aria-label`=paste('雙尾 t 分配、拒絕區與觀察到的 t 值',num(t)),
   tags$path(d=tail_path(-edge,-cv),fill='#f3c4ad'),
   tags$path(d=tail_path(cv,edge),fill='#f3c4ad'),
   tags$path(d=paste0('M',density_path(-edge,edge)),fill='none',stroke='#176f7a',`stroke-width`=2),
   tags$path(d='M30 110H390 M210 35V110',fill='none',stroke='#9bb1b5'),
   tags$line(x1=marker,x2=marker,y1=69,y2=110,stroke='#ac512e',`stroke-width`=2),
   tags$circle(cx=marker,cy=110,r=4,fill='#ac512e'),
   tags$g(fill='#173b44',`font-size`=13,
    axis_text(210,24,'H₀：ρ = 0'),axis_text(tx(-cv),132,num(-cv)),axis_text(210,132,'0'),axis_text(tx(cv),132,num(cv)))),
  tags$svg(viewBox='0 0 420 73',style='display:block',width='100%',role='img',
   `aria-label`=paste('95% Wald 信賴區間',paste(num(ci),collapse=' 至 ')),
   tags$line(x1=rx(-min(limit,1)),x2=rx(min(limit,1)),y1=50,y2=50,stroke='#9bb1b5'),
   tags$line(x1=210,x2=210,y1=0,y2=50,stroke='#9bb1b5',`stroke-dasharray`='4 3'),
   tags$line(x1=marker,x2=marker,y1=0,y2=25,stroke='#ac512e',`stroke-dasharray`='4 3'),
   tags$line(x1=rx(ci[1]),x2=rx(ci[2]),y1=25,y2=25,stroke='#176f7a',`stroke-width`=3),
   lapply(ci,function(endpoint)tags$line(x1=rx(endpoint),x2=rx(endpoint),y1=19,y2=31,stroke='#176f7a',`stroke-width`=2)),
   tags$circle(cx=marker,cy=25,r=4,fill='#176f7a'),
   tags$g(fill='#173b44',`font-size`=11,lapply(ticks,function(tick)axis_text(rx(tick),68,num(tick))))),
  p(tags$small(strong('95% Wald 信賴區間'), '｜r ± 1.96 × SE = [',paste(num(ci),collapse=', '),']。上圖將 t 的水平位置換算成 r，讓兩圖的觀察值對齊。')))
}
f_inference_plot <- function(observed,df1,df2,p_value){
 critical<-qf(.95,df1,df2)
 right<-min(max(qf(.995,df1,df2),observed*1.1),4*qf(.999,df1,df2))
 peak_x<-if(df1>2)(df1-2)/df1*df2/(df2+2) else 0
 peak_density<-df(if(df1==1)qf(.15,df1,df2) else peak_x,df1,df2)
 x<-function(value)30+360*value/right
 y<-function(value)123-82*pmin(df(value,df1,df2)/peak_density,1)
 path<-function(values)paste(sprintf('%.2f,%.2f',x(values),y(values)),collapse='L')
 grid<-sort(unique(c(seq(0,right,length.out=241),peak_x,critical)))
 marker<-x(min(observed,right))
 label_x<-max(77,min(343,x(peak_x)))
 tags$figure(style='margin:0',
  tags$svg(viewBox='0 0 420 153',width='100%',style='display:block',role='img',
   `aria-label`=paste0('H₀：ρ² = 0。F 分配自由度 ',df1,'、',df2,'。觀察 F = ',num(observed)),
   tags$path(d=paste0('M',x(critical),',123L',path(grid[grid>=critical]),'V123Z'),fill='#f3c4ad'),
   tags$path(d=paste0('M',path(grid)),fill='none',stroke='#176f7a',`stroke-width`=2),
   tags$path(d='M30 123H390',stroke='#9bb1b5'),
   tags$line(x1=x(critical),x2=x(critical),y1=y(critical),y2=128,stroke='#526f75'),
   tags$line(x1=marker,x2=marker,y1=72,y2=123,stroke='#ac512e',`stroke-width`=2),
   tags$circle(cx=marker,cy=123,r=4,fill='#ac512e'),
   tags$g(fill='#173b44',`font-size`=13,
    tags$text(x=label_x,y=27,`text-anchor`='middle','H₀：ρ² = 0'),
    tags$text(x=390,y=27,`text-anchor`='end',paste0('p = ',format.pval(p_value,digits=4))),
    tags$text(x=30,y=143,`text-anchor`='middle','0'),
    tags$text(x=max(76,x(critical)),y=143,`text-anchor`='middle','F',
     tags$tspan(`baseline-shift`='sub',`font-size`=9,'cv'),paste0(' = ',num(critical))),
    tags$text(x=391,y=143,`text-anchor`='end','F'))),
  tags$figcaption(tags$small('陰影為右尾拒絕區（α = .05）。紅線為觀察 F',
   if(observed>right)'，數值超出圖示範圍，標在右緣','。')))
}
coefficient_inference_plot <- function(index,label,estimate,se,observed,p_value,ci,df){
 title<-paste0('b',index,'｜',label)
 if(!all(is.finite(c(estimate,se,observed,p_value,ci)))||se<=0)
  return(tags$figure(class='coefficient-inference-card',tags$figcaption(strong(title)),p('此係數無法計算 t 檢定。')))
 cv<-qt(.975,df)
 # Both panels share the t coordinate: b / SE. This aligns b with t_obt and zero with the density centre.
 limit<-max(4,cv*1.55,abs(ci/se)*1.12,abs(observed)*1.12)
 x<-function(t)35+290*(t+limit)/(2*limit)
 bx<-function(b)x(b/se)
 y<-function(t)130-75*dt(t,df)/dt(0,df)
 path<-function(from,to){
  values<-sort(unique(c(seq(from,to,length.out=401),0,-cv,cv)))
  values<-values[values>=from & values<=to]
  paste(sprintf('%.2f,%.2f',x(values),y(values)),collapse='L')
 }
 tail<-function(from,to)paste0('M',x(from),',130L',path(from,to),'V130Z')
 marker<-x(observed)
 text_at<-function(x,y,label,...)tags$text(x=x,y=y,`text-anchor`='middle',label,...)
 subscript<-function(value)tags$tspan(`baseline-shift`='sub',`font-size`=8,value)
 arrow<-function(side,alpha=FALSE){
  threshold<-if(alpha)cv else abs(observed)
  target<-side*(threshold+min(.35,(limit-threshold)/2))
  tx<-x(target);ty<-130-(130-y(target))*(if(alpha).25 else .75)
  start<-if(alpha){if(side<0)42 else 318}else{if(side<0)82 else 278}
  sy<-if(alpha)105 else 70
  dx<-tx-start;dy<-ty-sy;length<-sqrt(dx*dx+dy*dy)
  ux<-dx/length;uy<-dy/length
  tags$g(class=if(alpha)'alpha-arrow' else 'p-arrow',stroke=if(alpha)'#203fa3' else '#bd791e',fill='none',`stroke-width`=1.4,
   tags$path(d=sprintf('M%.2f %.2fL%.2f %.2f',start,sy,tx,ty)),
   tags$path(d=sprintf('M%.2f %.2fL%.2f %.2fL%.2f %.2f',tx-7*ux+3*uy,ty-7*uy-3*ux,tx,ty,tx-7*ux-3*uy,ty-7*uy+3*ux)))
 }
 tags$figure(class='coefficient-inference-card',tags$figcaption(strong(title)),
  tags$svg(viewBox='0 0 380 252',width='100%',role='img',
   `aria-label`=paste0(title,'，t(',df,') = ',num(observed),'，p = ',format.pval(p_value,digits=4),
    '，95% 信賴區間 [',paste(num(ci),collapse=', '),']'),
   tags$path(d=tail(-limit,-cv),fill='#203fa3'),tags$path(d=tail(cv,limit),fill='#203fa3'),
   tags$path(d=tail(-limit,-abs(observed)),fill='#edba76',`fill-opacity`=.55,stroke='#bd791e',`stroke-width`=.7),
   tags$path(d=tail(abs(observed),limit),fill='#edba76',`fill-opacity`=.55,stroke='#bd791e',`stroke-width`=.7),
   tags$path(d=paste0('M',path(-limit,limit)),fill='none',stroke='#34535d',`stroke-width`=2),
   tags$line(x1=25,x2=330,y1=130,y2=130,stroke='#9bb1b5'),
   lapply(c(-cv,cv),function(v)tags$line(x1=x(v),x2=x(v),y1=y(v),y2=136,stroke='#334fbb',`stroke-width`=2)),
   tags$line(class='observed-t',x1=marker,x2=marker,y1=40,y2=130,stroke='#c63e40',`stroke-width`=2),
   arrow(-1),arrow(1),arrow(-1,TRUE),arrow(1,TRUE),
   tags$g(`font-size`=10,fill='#173b44',
    text_at(180,47,paste0('H₀：β',index,' = 0')),
    tags$text(x=marker,y=32,`text-anchor`=if(marker>280)'end' else if(marker<80)'start' else 'middle',fill='#b43236',
     't',subscript('obt'),paste0(' = ',num(observed))),
    text_at(180,84,'1 − α = .95'),
    text_at(64,65,paste0('p/2 = ',format.pval(p_value/2,digits=3)),fill='#98601c'),
    text_at(296,65,paste0('p/2 = ',format.pval(p_value/2,digits=3)),fill='#98601c'),
    text_at(42,99,'α/2 = .025',fill='#203fa3'),text_at(318,99,'α/2 = .025',fill='#203fa3'),
    tags$text(x=x(-cv)-3,y=151,`text-anchor`='end','−t',subscript('cv'),paste0(' = ',num(-cv))),
    text_at(180,151,'0'),
    tags$text(x=x(cv)+3,y=151,`text-anchor`='start','+t',subscript('cv'),paste0(' = ',num(cv))),
    tags$text(x=332,y=126,`text-anchor`='start',paste0('t(',df,')'))),
   tags$line(class='ci-zero',x1=bx(0),x2=bx(0),y1=167,y2=229,stroke='#9bb1b5',`stroke-dasharray`='3 3'),
   tags$line(x1=bx(ci[1]),x2=bx(ci[2]),y1=202,y2=202,stroke='#176f7a',`stroke-width`=3),
   lapply(ci,function(v)tags$line(x1=bx(v),x2=bx(v),y1=196,y2=208,stroke='#176f7a',`stroke-width`=2)),
   tags$circle(class='ci-estimate',cx=bx(estimate),cy=202,r=4,fill='#c63e40'),
   tags$g(`font-size`=11,fill='#173b44',
    text_at(bx(ci[1]),223,num(ci[1])),text_at(bx(ci[2]),223,num(ci[2])),
    text_at(bx(0),245,'0'),text_at(bx(estimate),186,paste0('b = ',num(estimate))))))
}

venn_circle_distance <- function(r2,radius=70){
 fraction<-function(distance){
  u<-pmin(1,pmax(0,distance/(2*radius)))
  (2*acos(u)-2*u*sqrt(1-u*u))/pi
 }
 target<-pmin(1,pmax(0,r2))
 if(target==0)return(2*radius)
 if(target==1)return(0)
 uniroot(function(distance)fraction(distance)-target,c(0,2*radius),tol=1e-10)$root
}

collinearity_venn <- function(j,label,others,r2,tolerance,y_label,other_indices,vif_value){
 distance<-venn_circle_distance(r2)
 left<-180-distance/2;right<-180+distance/2
 # Each SVG has its own clipping path, including when several results coexist.
 clip_id<-paste0('venn-',paste(sample(c(letters,0:9),16,replace=TRUE),collapse=''))
 tags$figure(class='collinearity-venn',hidden=if(j!=1L)'hidden' else NULL,
  tags$figcaption(strong(paste0('X',j,'：',label))),
  div(class='venn-metrics',style='display:flex;flex-wrap:wrap;gap:8px 16px;margin:10px 0;font-size:14px',
   strong(paste0('R²ⱼ = ',num(r2))),strong(paste0('允差 = ',num(tolerance))),strong(paste0('VIF = ',num(vif_value)))),
  tags$svg(viewBox='0 0 360 300',role='img',width='100%',`aria-label`=paste0(label,'與其他解釋欄重疊的變異比例 R²ⱼ = ',num(r2)),
   tags$defs(tags$clipPath(id=clip_id,tags$circle(cx=left,cy=177,r=70)),
    tags$pattern(id=paste0(clip_id,'-hatch'),width=6,height=6,patternUnits='userSpaceOnUse',
     tags$path(d='M0 6L6 0',stroke='#b9d7df',`stroke-width`=1))),
   tags$circle(class='venn-y',cx=180,cy=94,r=70,fill='#edf6f8'),
   tags$circle(cx=180,cy=94,r=70,fill=paste0('url(#',clip_id,'-hatch)'),stroke='#7951a3',`stroke-width`=2.5,`stroke-dasharray`='8 5'),
   tags$circle(cx=right,cy=177,r=70,fill='none',stroke='#19a55a',`stroke-width`=2),
   tags$circle(cx=left,cy=177,r=70,fill='none',stroke='#e34a4a',`stroke-width`=2),
   tags$g(class='venn-overlap',tabindex='0',role='img',`aria-label`=paste0('R²ⱼ = ',num(r2),'；允差 = ',num(tolerance)),
    tags$circle(cx=right,cy=177,r=70,`clip-path`=paste0('url(#',clip_id,')'),fill='#d69a37',`fill-opacity`=.45),
    tags$title(paste0('R²ⱼ = ',num(r2),'；允差 = 1 − R²ⱼ = ',num(tolerance))),
    tags$g(class='venn-tooltip',
     tags$rect(x=82,y=254,width=196,height=40,rx=6,fill='#173b44'),
     tags$text(x=180,y=271,`text-anchor`='middle',fill='white',`font-size`=12,paste0('R²ⱼ = ',num(r2))),
     tags$text(x=180,y=287,`text-anchor`='middle',fill='white',`font-size`=12,paste0('允差 = 1 − R²ⱼ = ',num(tolerance))))),
   tags$g(`font-size`=13,fill='#173b44',`text-anchor`='middle',`pointer-events`='none',
    tags$text(x=180,y=80,'Y'),tags$text(x=180,y=99,y_label),
    tags$text(x=left-36,y=181,paste0('X',j)),tags$text(x=left-36,y=200,'允差'),
    tags$text(x=right+36,y=181,if(length(others)==1L)paste0('X',other_indices) else '其他 X'),
    tags$text(x=180,y=195,'R²ⱼ'))),
  p(tags$small('其他解釋欄：',paste(others,collapse='、'),'。重疊部分是 X',j,' 可由其餘解釋欄共同解釋的變異；左側未重疊部分為允差。')),
  p(tags$small('橘色重疊面積占所選 X 圓的 ',num(100*r2,2),'%；其餘 ',num(100*tolerance,2),'% 為允差。上方淡色網底為 Y，Y 的重疊僅作示意。超過兩個解釋欄時，右圓合併表示其餘解釋欄。')))
}

display_collinearity <- function(v,labels){
 if(is.null(v))return(NULL)
 names_x<-unname(labels[v$變數])
 auxiliary_r2<-1-v$允差
 severity<-ifelse(v$VIF>10,'嚴重',ifelse(v$VIF>2,'不可忽略','問題不大'))
 severity_class<-c('問題不大'='collinearity-low','不可忽略'='collinearity-watch','嚴重'='collinearity-high')
 tagList(
  h4('共線性診斷'),
  p('逐一把某個解釋欄當成結果，用其他解釋欄做輔助迴歸。R²ⱼ 表示該欄的變異有多少比例可由其他欄解釋。'),
  div(class='collinearity-layout',
  div(class='collinearity-table',show_table(data.frame(變數=names_x,`輔助迴歸 R²ⱼ`=num(auxiliary_r2),
   允差=num(v$允差),VIF=num(v$VIF),嚴重程度=severity,check.names=FALSE),
   row_class=unname(severity_class[severity]),cell=function(i,j){
    value<-list(names_x,num(auxiliary_r2),num(v$允差),num(v$VIF),severity)[[j]][i]
    if(j!=1L)return(value)
    handler<-paste0("const root=this.closest('.collinearity-layout');root.querySelector('.venn-select').value='",i-1L,"';root.querySelectorAll('.collinearity-venn').forEach((el,i)=>{el.hidden=i!==",i-1L,";});")
    tags$button(type='button',class='venn-variable',onmouseenter=handler,onfocus=handler,onclick=handler,
     `aria-label`=paste0('查看',value,'的共線性 Venn 圖'),value)
   })),
  div(class='collinearity-diagrams',
   tags$label(style='display:block;margin:10px auto;max-width:360px','選擇 X',
    tags$select(class='form-control venn-select',style='width:220px;max-width:100%;margin-top:6px',
     onchange="const selected=Number(this.value);this.closest('.collinearity-layout').querySelectorAll('.collinearity-venn').forEach((el,i)=>{el.hidden=i!==selected;});",
     lapply(seq_along(names_x),function(j)tags$option(value=j-1L,paste0('X',j,'：',names_x[j]))))),
   div(`aria-live`='polite',lapply(seq_along(names_x),function(j)
   collinearity_venn(j,names_x[j],names_x[-j],auxiliary_r2[j],v$允差[j],unname(labels[1]),seq_along(names_x)[-j],v$VIF[j]))))),
  p(tags$small('依課本第 15 章判讀。問題不大：VIF ≤ 2，允差 ≥ .50。不可忽略：2 < VIF ≤ 10，.10 ≤ 允差 < .50（Sellin, 1990）。嚴重：VIF > 10，允差 < .10（Cohen 等人，2003，頁 423）。分級以未四捨五入的數值判定。')),
  tags$details(tags$summary('查看各欄計算過程'),
   tags$ol(lapply(seq_along(names_x),function(j)tags$li(
    strong(names_x[j]),'。用 ',paste(names_x[-j],collapse='、'),' 預測，得到 R²ⱼ = ',num(auxiliary_r2[j]),'。',
    '允差 = 1 − ',num(auxiliary_r2[j]),' ≈ ',num(v$允差[j]),'。',
    'VIF = 1 ÷ ',num(v$允差[j]),' ≈ ',num(v$VIF[j]),'。'))),
   p('計算採用未四捨五入的數值。虛擬變數與多項式按實際納入模型的欄位計算。')),
  p('允差越接近 0、VIF 越大，代表該欄與其他欄的重疊越多。VIF 接近 1 時，係數的變異幾乎沒有膨脹。例如 VIF = 4 表示估計變異為無共線性時的 4 倍，標準誤為 2 倍。'))
}
display_result <- function(analysis, extra=NULL, book=FALSE, section="all", fit=NULL) {
 d <- analysis$data
 kind <- analysis$kind
 labels <- analysis$labels
 if(kind %in% c('cor','pb')){
  r <- cor_fit(d)
  se <- (1-r$estimate^2)/sqrt(nrow(d))
  ci <- r$estimate+c(-1,1)*qnorm(.975)*se
  return(tagList(
   h3(paste0(if(kind=='pb')analysis$x_name else labels[2]," × ",labels[1])),
   p('配對有效 n = ',nrow(d),'｜r = ',num(r$estimate)),
   h4('雙尾 t 檢定'),
   p('t(',r$parameter,') = ',num(r$statistic),'｜p = ',format.pval(r$p.value,digits=4)),
   cor_inference_plots(unname(r$statistic),unname(r$parameter),unname(r$estimate),ci),
   if(any(abs(ci)>1))p('Wald 近似區間超出相關係數的範圍 [−1, 1]。'),
   if(kind=='pb')p('正相關表示編碼 1 組的平均數較高。')))
 }
 if(is.null(fit))fit<-fit_design(d)
 s <- summary(fit)
 f <- s$fstatistic
 p_model<-pf(f[1],f[2],f[3],lower.tail=FALSE)
 n<-nobs(fit)
 k<-unname(f[2])
 residual_df<-unname(f[3])
 f_critical<-qf(.95,k,residual_df)
 sse<-deviance(fit)
 ssr<-sum((fitted(fit)-mean(d$y))^2)
 sst<-ssr+sse
 msr<-ssr/k
 mse<-sse/residual_df
 overview<-tagList(h3(paste0('結果變數｜',labels[1])),
  p('有效 n = ',nrow(d),'｜R² = ',num(s$r.squared),'｜調整後 R² = ',num(s$adj.r.squared),'｜殘差 SE = ',num(s$sigma)),
  tags$details(tags$summary('查看 R² 與調整後 R² 的計算過程'),tags$ol(
   tags$li('平方和。SS',tags$sub('reg'),' = Σ(Ŷᵢ − Ȳ)² = ',num(ssr),'。SS',tags$sub('error'),' = Σ(Yᵢ − Ŷᵢ)² = ',num(sse),'。SS',tags$sub('total'),' = SS',tags$sub('reg'),' + SS',tags$sub('error'),' = ',num(sst),'。'),
   tags$li('R² = 1 − SS',tags$sub('error'),' ÷ SS',tags$sub('total'),' = 1 − ',num(sse),' ÷ ',num(sst),' ≈ ',num(s$r.squared),'。'),
   tags$li('調整後 R² = 1 − [SS',tags$sub('error'),' ÷ (n − k − 1)] ÷ [SS',tags$sub('total'),' ÷ (n − 1)]。',
    '代入得 1 − (',num(sse),' ÷ ',residual_df,') ÷ (',num(sst),' ÷ ',n-1L,') ≈ ',num(s$adj.r.squared),'。k = ',k,'，為模型的解釋欄數。'))),
  h4('R² 的整體 F 檢定'),
  p('F(',f[2],', ',f[3],') = ',num(f[1]),'｜Fcv = ',num(f_critical),'｜p = ',format.pval(p_model,digits=4)),
  tags$details(tags$summary('查看 F 檢定的計算過程'),tags$ol(
   tags$li('分子自由度 = k = ',k,'。分母自由度 = n − k − 1 = ',n,' − ',k,' − 1 = ',residual_df,'。'),
   tags$li('迴歸均方 MSR = SS',tags$sub('reg'),' ÷ k = ',num(ssr),' ÷ ',k,' ≈ ',num(msr),'。殘差均方 MSE = SS',tags$sub('error'),' ÷ (n − k − 1) = ',
    num(sse),' ÷ ',residual_df,' ≈ ',num(mse),'。'),
   tags$li('F = MSR ÷ MSE = ',num(msr),' ÷ ',num(mse),' ≈ ',num(f[1]),'。p 為 H₀ 下 F 分配的右尾機率 P(F ≥ ',
    num(f[1]),') = ',format.pval(p_model,digits=4),'。'))),
  if(is.finite(f[1]))f_inference_plot(unname(f[1]),unname(f[2]),unname(f[3]),p_model),
  if(!is.finite(f[1]))p('H₀：ρ² = 0'))
 if(section=='overview')return(overview)
 table_num<-function(x)sprintf('%.3f',round(x,3)+0)
 table_p<-function(p)ifelse(p<.0001,sprintf('%.3e',p),sprintf('%.4f',p))
 anova_table<-tagList(h4('變異數分析（ANOVA）'),
  div(class='anova-table',show_table(data.frame(變異來源=c('迴歸','殘差','總計'),
   平方和=table_num(c(ssr,sse,sst)),自由度=c(k,residual_df,n-1L),
   均方=table_num(c(msr,mse,sst/(n-1L))),F=c(table_num(f[1]),'—','—'),
   Fcv=c(table_num(f_critical),'—','—'),
   p=c(table_p(p_model),'—','—'),check.names=FALSE))))
 coef <- s$coefficients
 p_coef<-coef[,4]
 stars<-significance_stars(p_coef)
 ci <- confint(fit)
 standardized_b<-coef[-1,1]*vapply(d[-1],sd,numeric(1))/sd(d$y)
 v<-vif_table(fit)
 tolerance<-if(is.null(v))1 else v$允差
 vif<-if(is.null(v))1 else v$VIF
 t <- data.frame(變數=c('截距',unname(labels[-1])),b=table_num(coef[,1]),顯著性=stars,SE=table_num(coef[,2]),t=table_num(coef[,3]),
  p=table_p(p_coef),`b′`=c('—',table_num(standardized_b)),下限=table_num(ci[,1]),上限=table_num(ci[,2]),
  允差=c('—',table_num(tolerance)),VIF=c('—',table_num(vif)),check.names=FALSE)
 tagList(if(section=='all')overview,anova_table,
  if(book||section=='details')h4('迴歸係數、雙尾 t 檢定與 95% 信賴區間'),
  div(class='coefficient-table',
   show_table(t,row_class=ifelse(nzchar(stars),'significant-coefficient',NA_character_)),
   p(tags$small('* p < .05　 ** p < .01　 *** p < .001')),
   p(tags$small('b′ = b × SD(X) ÷ SD(Y)。下限和上限是未標準化係數 b 的 95% 信賴區間。')),
   file_link('下載係數表 CSV','regression-coefficients.csv',
    paste0('\ufeff',paste(capture.output(write.csv(t,row.names=FALSE)),collapse='\n')),'text/csv')),
  tags$details(class='coefficient-inference',tags$summary('查看迴歸係數的雙尾 t 檢定圖'),
   p(tags$small('α = .05；藍色為雙尾拒絕區，橘色為觀察 t 對應的雙尾 p 面積，紅線為觀察 t。各圖下方另以係數原始尺度呈現 95% 信賴區間。')),
   div(class='coefficient-inference-grid',lapply(seq_len(nrow(coef)),function(i)
    coefficient_inference_plot(i-1L,t$變數[i],coef[i,1],coef[i,2],coef[i,3],coef[i,4],ci[i,],residual_df)))),
  display_collinearity(v,labels),
  if(!is.null(extra))extra)
}
shade_quadrants <- function(x,y,limits){
 mx<-mean(x);my<-mean(y)
 rect(c(mx,limits[1],limits[1],mx),c(my,my,limits[3],limits[3]),
      c(limits[2],mx,mx,limits[2]),c(limits[4],limits[4],my,my),
      col=c('#e8f4f1','#f6f0e7','#e8f4f1','#f6f0e7'),border=NA)
}
quadrant_colors <- c('#147684','#a64b22','#6953a0','#35663d','#626d77')
quadrant_index <- function(x,y,mx=mean(x),my=mean(y)){
 dx<-x-mx;dy<-y-my
 on_axis<-abs(dx)<=1e-10*pmax(1,abs(x),abs(mx)) | abs(dy)<=1e-10*pmax(1,abs(y),abs(my))
 q<-ifelse(dx>0,ifelse(dy>0,1L,4L),ifelse(dy>0,2L,3L))
 q[on_axis]<-5L
 q
}
add_quadrants <- function(x,y) {
 center_x<-mean(x);center_y<-mean(y)
 limits<-par('usr')
 abline(v=center_x,h=center_y,col='#687e83',lty=2,lwd=1.5)
 mtext(expression(bar(X)),side=1,at=center_x,line=1.5,col='#465e63')
 mtext(expression(bar(Y)),side=2,at=center_y,line=2.35,col='#465e63',las=1)
 margin_x<-diff(limits[1:2])*.03; margin_y<-diff(limits[3:4])*.04
 text(limits[c(2,1,1,2)]+c(-1,1,1,-1)*margin_x,
      c(rep(limits[4]-margin_y,2),rep(limits[3]+margin_y,2)),
      paste0('Q',1:4),col='#465e63',font=2,cex=.87)
 counts<-tabulate(quadrant_index(x,y,mx=center_x,my=center_y),nbins=5)
 caption<-paste0(paste0('Q',1:4,': ',counts[1:4],collapse='   |   '),'   |   On mean lines: ',counts[5])
 mtext(caption,side=1,line=4.35,cex=.82,col='#465e63')
}
axis_scale <- function(values, limits, standardize, discrete=NULL) {
 center<-mean(values);spread<-sd(values)
 if(standardize&&is.finite(spread)&&spread>0){
  bound<-(limits-center)/spread
  first<-ceiling(2*bound[1]);last<-floor(2*bound[2])
  ticks<-if(first<=last)seq.int(first,last)/2 else numeric()
  # Keep half-step grid lines. On unusually long axes, label a subset to avoid overlap.
  step<-if(length(ticks)>30)2 else if(length(ticks)>17)1 else .5
  labels<-ifelse(abs(ticks/step-round(ticks/step))<1e-10,as.character(ticks),'')
  return(list(at=center+spread*ticks,labels=labels))
 }
 list(at=discrete,labels=TRUE)
}
plot_controls <- function(prefix) {
 div(class='plot-controls',
  checkboxInput(paste0(prefix,'_quadrants'),'四象限'),
  checkboxInput(paste0(prefix,'_mean'),'平均交點'),
  checkboxInput(paste0(prefix,'_equation'),'方程式'),
  checkboxInput(paste0(prefix,'_zx'),'X 軸 z'),
  checkboxInput(paste0(prefix,'_zy'),'Y 軸 z'),
  if(prefix %in% c('survey','manual'))uiOutput(paste0(prefix,'_fitted_control')))
}
equation_label <- function(a,zx,zy,plot_label=FALSE,model=NULL){
 d<-a$data;kind<-a$kind
 if(kind %in% c('cor','pb'))cor_fit(d)
 if(is.null(model))model<-fit_design(d)
 x<-d[[2]];y<-d$y
 mult<-kind=='lm'&&ncol(d)>2
 named_design<-mult||kind=='dummy'
 center_y<-if(zy)mean(y) else 0
 scale_y<-if(zy)sd(y) else 1
 target<-if(plot_label){if(zy)'zY_hat' else 'Y_hat'} else if(zy)'ẑᵧ' else 'ŷ'
 beta<-unname(coef(model))
 if(named_design){
  coefs<-c((beta[1]-center_y)/scale_y,beta[-1]/scale_y)
  terms<-if(plot_label){if(mult)paste0('X',seq_len(ncol(d)-1L)) else paste0('D',seq_len(ncol(d)-1L))}else unname(a$labels[-1])
 }else{
  center_x<-if(zx)mean(x) else 0
  scale_x<-if(zx)sd(x) else 1
  # Substitute X = mean(X) + SD(X) × zX into the fitted polynomial.
  degrees<-seq_along(beta)-1L
  coefs<-vapply(degrees,function(j){
   k<-degrees[degrees>=j]
   sum(beta[k+1L]*choose(k,j)*center_x^(k-j)*scale_x^j)/scale_y
  },numeric(1))
  coefs[1]<-coefs[1]-center_y/scale_y
  term<-if(zx){if(plot_label)'zX' else 'zₓ'} else 'X'
  powers<-if(plot_label)c('^2','^3') else c('²','³')
  terms<-c(term,if(length(beta)>2)paste0(term,powers[seq_len(length(beta)-2L)]))
 }
 coefs[abs(coefs)<.00005]<-0
 paste0(target,' = ',chart_num(coefs[1]),paste(sprintf(' %s %s %s %s',
  ifelse(coefs[-1]<0,if(plot_label)'-' else '−','+'),chart_num(abs(coefs[-1])),if(plot_label)'*' else '×',terms),collapse=''))
}
plot_equation <- function(a,zx,zy){
 d<-a$data;kind<-a$kind
 mult<-kind=='lm'&&ncol(d)>2
 named_design<-mult||kind=='dummy'
 div(class='equation-box',span(class='sr-only','迴歸方程式 ',equation_label(a,zx,zy)),
  if(kind=='pb')p('方程式中的 X 為 0／1 組別編碼。'),
  if(named_design)p(paste(paste0(if(mult)'X' else 'D',seq_len(ncol(d)-1L),' = ',unname(a$labels[-1])),collapse='｜')),
  if(mult)p('圖的 X 軸是模型預測值；方程式列的是完整模型的原始預測變數。'),
  if(named_design&&zx)p('X 軸的 z 分數只套用到圖上的橫軸。'))
}
fitted_axis <- function(a,use_fitted=FALSE)a$kind=='lm'&&(ncol(a$data)>2||use_fitted)
plot_x <- function(a,fit=NULL,use_fitted=FALSE){
 d<-a$data
 if(fitted_axis(a,use_fitted))return(fitted(if(is.null(fit))fit_design(d) else fit))
 if(a$kind=='dummy'&&ncol(d)>2)return(max.col(cbind(1-rowSums(d[-1]),d[-1]))-1L)
 d[[2]]
}
plot_offsets <- function(x) {
 offset<-numeric(length(x))
 for(group in unique(x)){
  rows<-which(x==group)
  if(length(rows)>1L)offset[rows]<-.16*sin(seq_along(rows)*2.399963)
 }
 offset
}
pair_label <- function(x,y,zx,zy)paste0('(',paste(ifelse(c(zx,zy),'0',chart_num(c(x,y))),collapse=', '),')')
plot_analysis <- function(a,quadrants=FALSE,zx=FALSE,zy=FALSE,show_mean=FALSE,use_fitted=FALSE){
 d<-a$data;kind<-a$kind
 model_plot<-fitted_axis(a,use_fitted)
 group_plot<-kind %in% c('dummy','pb')
 fit<-if(kind %in% c('cor','pb'))NULL else fit_design(d)
 palette<-c('#176f7a','#ac512e','#7465a1','#567537','#a15378')
 x_plot<-plot_x(a,fit,use_fitted)
 groups<-sort(unique(x_plot))
 point_colors<-if(quadrants)quadrant_colors[quadrant_index(x_plot,d$y)] else rep('#176f7a',nrow(d))
 xlim<-if(group_plot)range(groups)+c(-.62,.62) else range(x_plot)
 ylim<-extendrange(d$y,f=.11)
 sx<-sd(x_plot);sy<-sd(d$y)
 equal_z<-zx&&zy&&is.finite(sx)&&sx>0&&is.finite(sy)&&sy>0
 if(equal_z){
  mx<-mean(x_plot);my<-mean(d$y)
  zlim<-extendrange(c((xlim-mx)/sx,(range(d$y)-my)/sy,0),f=.07)
  xlim<-mx+sx*zlim
  ylim<-my+sy*zlim
 }
 par(mar=c(if(quadrants)5.3 else 3.8,4.2,.7,1.1),family='sans',las=1,
  pty='s',
  cex.axis=1.0,cex.lab=1.03,col.axis='#456168',col.lab='#244c55',fg='#9bb1b5')
 plot(x_plot,d$y,type='n',xlim=xlim,ylim=ylim,axes=FALSE,
  asp=if(equal_z)sx/sy else NA_real_,
  xlab=paste0(if(group_plot)'Group' else if(model_plot)'Predicted Y' else 'X',if(zx)' (z)'),
  ylab=paste0(if(model_plot)'Observed Y' else 'Y',if(zy)' (z)'))
 limits<-par('usr')
 if(quadrants)shade_quadrants(x_plot,d$y,limits)
 else rect(limits[1],limits[3],limits[2],limits[4],col='#f7fafb',border=NA)
 ticks_x<-axis_scale(x_plot,limits[1:2],zx,if(group_plot)groups else NULL)
 ticks_y<-axis_scale(d$y,limits[3:4],zy)
 abline(h=if(is.null(ticks_y$at))axTicks(2) else ticks_y$at,col='#dce8ea')
 if(!group_plot)abline(v=if(is.null(ticks_x$at))axTicks(1) else ticks_x$at,col='#e5eef0')
 axis(1,at=ticks_x$at,labels=ticks_x$labels,col='#a1b6b9',col.ticks='#a1b6b9')
 axis(2,at=ticks_y$at,labels=ticks_y$labels,col='#a1b6b9',col.ticks='#a1b6b9')
 if(quadrants)add_quadrants(x_plot,d$y)
 plot_locations<-x_plot
 if(group_plot){
  for(i in seq_along(groups)){
   x<-groups[i]
   y<-d$y[x_plot==x]
   # Deterministic offsets prevent point movement when toggling overlays.
   offset<-plot_offsets(x_plot)[x_plot==x]
   color<-palette[(i-1L)%%length(palette)+1L]
   plot_locations[x_plot==x]<-x+offset
   dot_color<-if(quadrants)point_colors[x_plot==x] else color
   points(x+offset,y,pch=21,cex=if(length(y)>60).85 else 1.18,
    col=adjustcolor(dot_color,.83),bg=adjustcolor(dot_color,.52),lwd=.8)
   segments(x-.22,mean(y),x+.22,mean(y),col=color,lwd=3)
   points(x,mean(y),pch=23,bg=color,col='white',cex=1.42,lwd=1)
  }
 }else{
  if(model_plot)abline(0,1,col='#284e85',lwd=2,lty=2)
  else if(kind=='poly'){
   x<-seq(min(x_plot),max(x_plot),length.out=150)
   nd<-as.data.frame(lapply(seq_len(ncol(d)-1),function(i)x^i))
   names(nd)<-names(d)[-1]
   lines(x,predict(fit,nd),col='#284e85',lwd=2.6)
  }else abline(lm(y~x1,d),col='#284e85',lwd=2.6)
  points(x_plot,d$y,pch=21,cex=if(nrow(d)>100).82 else 1.16,lwd=.8,
   col=adjustcolor(point_colors,.8),bg=adjustcolor(point_colors,if(nrow(d)>100).38 else .66))
 }
 if(show_mean){
  mx<-mean(x_plot);my<-mean(d$y)
  points(mx,my,pch=21,col='#244c55',bg='white',cex=1.27,lwd=1.6)
  label<-pair_label(mx,my,zx,zy)
  px<-diff(limits[1:2])*.016;py<-diff(limits[3:4])*.025
  w<-strwidth(label,cex=.86);h<-strheight(label,cex=.86)
  candidates<-rbind(c(mx+px,my+py),c(mx-px-w,my+py),c(mx+px,my-py-h),c(mx-px-w,my-py-h))
  overlap<-apply(candidates,1,function(pos){
   if(pos[1]<limits[1]||pos[1]+w>limits[2]||pos[2]<limits[3]||pos[2]+h>limits[4])return(Inf)
   sum(plot_locations>=pos[1]-px & plot_locations<=pos[1]+w+px &
       d$y>=pos[2]-py & d$y<=pos[2]+h+py)
  })
  location<-candidates[which.min(overlap),]
  text(location[1],location[2],label,adj=c(0,0),cex=.86,font=2,col='#244c55')
 }

}
plot_key <- function(a,use_fitted=FALSE){
 labels<-a$labels
 if(a$kind %in% c('pb','dummy')){
  return(div(class='plot-key',
   span(paste0('Y｜',labels[1])),
   lapply(seq_along(a$groups),function(i)span(paste0(i-1L,'｜',a$groups[i]))),
   span('◆ 組別平均')))
 }
 if(fitted_axis(a,use_fitted))return(div(class='plot-key',span('X｜預測值 Ŷ'),span(paste0('Y｜',labels[1])),span('藍色虛線｜預測等於觀測')))
 div(class='plot-key',span(paste0('X｜',labels[2])),span(paste0('Y｜',labels[1])),span('藍色線｜擬合值'))
}
data_selection <- function(prefix,d,kind,current_x=NULL,current_y=NULL){
 numeric_names <- names(d)[vapply(d,is.numeric,logical(1))]
 category_names <- setdiff(names(d),numeric_names)
 groups <- if(length(category_names))unique(c(category_names,numeric_names[vapply(d[numeric_names],function(x)length(unique(na.omit(x)))<=15,logical(1))])) else numeric_names
 x_choices <- if(kind %in% c('pb','dummy'))groups else numeric_names
 if(prefix=='survey'&&kind %in% c('cor','lm'))x_choices<-unique(c(intersect('性別',names(d)),x_choices))
 default_y <- if(prefix=='survey' && '手機遊戲成癮' %in% numeric_names)'手機遊戲成癮' else tail(numeric_names,1)
 y <- if(length(current_y)==1L && current_y %in% numeric_names) current_y else default_y
 x <- setdiff(intersect(current_x,x_choices),y)
 if(!length(x))x <- if(prefix=='survey' && '玩手遊時間' %in% x_choices && !kind %in% c('pb','dummy'))'玩手遊時間' else head(setdiff(x_choices,y),1)
 if(kind!='lm')x<-head(x,1)
 list(numeric_names=numeric_names,x_choices=x_choices,x=x,y=y)
}
data_controls <- function(prefix,d,kind,current_x=NULL,current_y=NULL){
 options<-data_selection(prefix,d,kind,current_x,current_y)
 x_choices<-setNames(options$x_choices,options$x_choices)
 if(prefix=='survey'&&kind %in% c('cor','lm')){
  labels<-c('性別'='性別（1:男）','是否為 iPhone'='iPhone(1:是;0:否)','是否吃到飽'='吃到飽(1:是;0:否)')
  names(x_choices)<-ifelse(x_choices %in% names(labels),unname(labels[x_choices]),x_choices)
 }
 predictor_choices<-x_choices[x_choices!=options$y]
 y_control<-select(paste0(prefix,'_y'),'Y 結果變數',options$numeric_names,selected=options$y)
 if(prefix=='survey'&&kind=='lm')return(tagList(
  row_controls(y_control),
  div(class='predictor-options',
   checkboxGroupInput(paste0(prefix,'_x'),'X 解釋變數（可複選）',predictor_choices,selected=options$x,width='100%'))))
 row_controls(
  y_control,
  if(kind=='lm')div(class='predictor-options',
   checkboxGroupInput(paste0(prefix,'_x'),'X 解釋變數（可複選）',predictor_choices,selected=options$x))
  else select(paste0(prefix,'_x'),'X 變數',x_choices,selected=options$x),
  if(kind=='poly')select(paste0(prefix,'_degree'),'多項式次數',2:3))
}
cor_critical <- function(n,alpha,tails){
 df<-n-2L
 t<-qt(1-alpha/tails,df)
 data.frame(N=n,df=df,t=t,r=t/sqrt(t^2+df))
}
critical_controls <- function(){
 card(h3('樣本數與相關係數臨界值'),
  p('檢定 H₀：ρ = 0 時，df = N − 2。拖曳滑桿或圖上的虛線調整樣本數 N。'),
  row_controls(select('critical_tails','檢定方向',c('雙尾'='2','右尾'='right','左尾'='left')),
   select('critical_alpha','顯著水準 α',c('0.10'='.10','0.05'='.05','0.02'='.02','0.01'='.01'),selected='.05')),
  sliderInput('critical_n','配對樣本數 N',min=3,max=2000,value=10,step=1,width='340px',sep='',ticks=FALSE),
  div(class='critical-chart',h4('自由度與相關係數臨界值'),critical_curve_svg(),
   uiOutput('critical_lookup'),tags$details(tags$summary('查看臨界值對照表'),uiOutput('critical_table'))))
}
critical_curve_svg <- function(){
 n<-3:2000
 values<-lapply(c(.01,.05,.10),function(alpha)cor_critical(n,alpha,2)$r)
 values_json<-jsonlite::toJSON(values,digits=9)
 tags$div(id='critical-curve',class='interactive-correlation-curve',`data-values`=as.character(values_json))
}
ui <- fluidPage(
 tags$head(tags$link(rel="stylesheet", href="https://hawjeng.github.io/assets/lab-return.css")),
 tags$head(tags$title('相關與迴歸｜統計互動教材'),tags$link(rel='stylesheet',href='style.css?v=regression-table-width'),
  tags$script(src='console.js?v=correlation-png'),tags$script(src='critical-curve.js?v=single-critical-curve')),
 div(class='mast',tags$a(class='lab-return',href='https://hawjeng.github.io/resources.html#statistics-apps','← 返回教學與專案'),
  p(class='eyebrow',lang='en','STATISTICS LAB · CORRELATION AND REGRESSION'),
  h1('相關與迴歸'),p('從兩個變數的散布圖，到多元模型與個案診斷。')),
 tabsetPanel(id='unit',
  tabPanel('原理說明',tabsetPanel(id='theory_topic',
   tabPanel('相關分析',value='critical',
    div(class='correlation-layout',
     div(includeHTML('www/correlation-story.html'),includeHTML('www/correlation-formulas.html')),
     card(h3('操作散布圖的四象限'),
      p('拖動觀測點，看看各點落在哪個象限，以及 Pearson r 如何改變。'),
      tags$iframe(class='diag-frame correlation-frame',title='可拖曳的四象限散布圖',src='influence.html?mode=correlation&v=pearson-overlay'))),
    includeHTML('www/correlation.html'),
    critical_controls()),
   tabPanel('迴歸分析',value='basics',
    includeHTML('www/theory.html'),
    div(class='correlation-layout',div(includeHTML('www/simple-regression.html')),includeHTML('www/diagnostics.html')),
    includeHTML('www/regression-extensions.html')),
   tabPanel('多元迴歸',value='multiple',
    div(class='correlation-layout',div(includeHTML('www/multiple-intro.html')),
     card(h3('比較預測值與實際值'),
      select('multiple_example','課本案例',c('家庭開銷｜人口數與社經地位'='house','體重｜年齡與身高'='weight')),
      div(class='chart-panel',plotOutput('multiple_fit_plot',height=420)),
      uiOutput('multiple_fit_summary'))),
    includeHTML('www/multiple.html')))),
  tabPanel('課本範例',card(select('case','課本案例',case_choices(FALSE)),uiOutput('case_options'),uiOutput('case_source'),downloadButton('case_csv','下載案例原始 CSV')),
   card(div(class='book-example-layout book-plot-right',div(class='chart-results',uiOutput('book_result')),div(class='chart-panel',plot_controls('book'),uiOutput('book_plot_key'),div(class='plot-surface',plotOutput('book_plot',height=440,hover=hoverOpts('book_hover',delay=75,nullOutside=TRUE)),uiOutput('book_point_tip',class='plot-label-layer'),uiOutput('book_plot_label',class='plot-label-layer')),uiOutput('book_equation_text'),tags$button(type='button',class='btn btn-default',onclick='downloadPlot(this)','下載圖形 PNG'))),
    uiOutput('book_coefficients'),uiOutput('book_diagnostics'))),
  tabPanel('調查習作',
   card(h3('手機使用行為調查'),p('預設案例為玩手遊時間與手機遊戲成癮的 Pearson 相關。可切換全體或單一星座，也可改選變數。'),
    tags$details(tags$summary('載入其他調查資料'),
     p('將 data3.xlsx 的 Cleaned_Data 工作表另存為 CSV UTF-8，再選取 CSV。'),
     fileInput('survey_file','選擇調查逐筆資料 CSV',accept='.csv')),
    row_controls(uiOutput('survey_group'),select('survey_method','分析方法',methods)),uiOutput('survey_options'),uiOutput('survey_levels'),
    downloadButton('raw_survey','下載逐筆分析資料 CSV')),
   card(plot_controls('survey'),div(class='book-example-layout',div(class='chart-panel',uiOutput('survey_plot_key'),div(class='plot-surface',plotOutput('survey_plot',height=520,hover=hoverOpts('survey_hover',delay=75,nullOutside=TRUE)),uiOutput('survey_point_tip',class='plot-label-layer'),uiOutput('survey_plot_label',class='plot-label-layer')),uiOutput('survey_equation_text'),tags$button(type='button',class='btn btn-default',onclick='downloadPlot(this)','下載圖形 PNG')),div(class='chart-results',uiOutput('survey_result'))),
    uiOutput('survey_coefficients'),uiOutput('survey_diagnostics'),uiOutput('survey_correlation_matrix'))),
  tabPanel('習題解答',card(select('exercise','習題',case_choices(TRUE)),uiOutput('exercise_options'),uiOutput('exercise_source'),downloadButton('exercise_csv','下載習題原始 CSV')),
   card(plot_controls('exercise'),div(class='chart-panel',uiOutput('exercise_plot_key'),div(class='plot-surface',plotOutput('exercise_plot',height=520,hover=hoverOpts('exercise_hover',delay=75,nullOutside=TRUE)),uiOutput('exercise_point_tip',class='plot-label-layer'),uiOutput('exercise_plot_label',class='plot-label-layer')),uiOutput('exercise_equation_text'),tags$button(type='button',class='btn btn-default',onclick='downloadPlot(this)','下載圖形 PNG')),div(class='chart-results',uiOutput('exercise_result'),uiOutput('exercise_diagnostics')),uiOutput('worked_answers'))),
  tabPanel('R 與 Python 語法',
   card(h3('語法與執行結果'),
    row_controls(select('code_scope','分析來源',c('課本範例'='book','習題解答'='exercise','調查習作'='survey','自行輸入'='manual')),
     select('lang','語言',c('R','Python'))),
    p('沿用各單元目前的設定。下載語法與 analysis.csv，放在同一資料夾後依畫面指令執行。'),
    div(class='console-grid',
     div(uiOutput('script_text')),
     div(h4('主控台原始輸出'),uiOutput('console'))))),
  tabPanel('自行輸入',
   card(h3('輸入逐筆資料'),p('第一列填變數名稱，欄位以逗號分隔。類別可填文字，缺失值留空。'),
    textAreaInput('manual_csv','CSV 資料','學習時間,練習次數,成績\n2,3,61\n4,4,68\n5,8,75\n7,5,77\n8,7,83\n9,10,88\n10,8,91',rows=8,width='100%'),
    select('manual_method','分析方法',methods),uiOutput('manual_options'),uiOutput('manual_levels')),
   card(plot_controls('manual'),div(class='chart-panel',uiOutput('manual_plot_key'),div(class='plot-surface',plotOutput('manual_plot',height=520,hover=hoverOpts('manual_hover',delay=75,nullOutside=TRUE)),uiOutput('manual_point_tip',class='plot-label-layer'),uiOutput('manual_plot_label',class='plot-label-layer')),uiOutput('manual_equation_text'),tags$button(type='button',class='btn btn-default',onclick='downloadPlot(this)','下載圖形 PNG')),div(class='chart-results',uiOutput('manual_result'),uiOutput('manual_diagnostics'))))))
server <- function(input,output,session){
 multiple_example<-reactive({
  d<-case_data(req(input$multiple_example))
  prepare_design(d,'lm',head(names(d),-1),tail(names(d),1))
 })
 output$multiple_fit_plot<-renderPlot(plot_analysis(multiple_example()))
 output$multiple_fit_summary<-renderUI({
  a<-multiple_example()
  fit<-fit_design(a$data)
  m<-summary(fit)
  tagList(p(paste0('有效 N = ',nobs(fit),'｜R² = ',num(m$r.squared),'｜調整後 R² = ',num(m$adj.r.squared))),
   display_collinearity(vif_table(fit),a$labels))
 })
 critical_settings<-reactive({
  req(input$critical_n,input$critical_alpha,input$critical_tails)
  direction<-input$critical_tails
  list(n=input$critical_n,alpha=as.numeric(input$critical_alpha),tails=if(direction=='2')2L else 1L,
       sign=if(direction=='2')'±' else if(direction=='left')'−' else '')
 })
 observeEvent(input$critical_curve_n,{
  n<-input$critical_curve_n
  if(is.numeric(n)&&length(n)==1L&&is.finite(n)&&n>=3&&n<=2000)
   updateSliderInput(session,'critical_n',value=round(n))
 })
 output$critical_lookup<-renderUI({
  q<-critical_settings();v<-cor_critical(q$n,q$alpha,q$tails)
  div(class='equation-box',p(strong('目前 N = ',v$N),'｜df = ',v$df,
   '｜t 臨界值 = ',paste0(q$sign,num(v$t)),'｜r 臨界值 = ',paste0(q$sign,num(v$r))),
   p('|r 臨界值| = |t 臨界值| / √(t 臨界值² + df)。'))
 })
 output$critical_table<-renderUI({
  q<-critical_settings()
  n<-sort(unique(c(3:12,15,20,25,30,40,50,52,75,100,102,200,385,500,1000,1538,2000,q$n)))
  d<-cor_critical(n,q$alpha,q$tails)
  row<-function(i)tags$tr(class=if(d$N[i]==q$n)'active-critical',
   tags$td(d$N[i]),tags$td(d$df[i]),tags$td(paste0(q$sign,num(d$t[i]))),tags$td(paste0(q$sign,num(d$r[i]))))
  div(class='table-scroll critical-table',tags$table(
   tags$thead(tags$tr(tags$th('配對樣本數 N'),tags$th('自由度 df'),tags$th('t 臨界值'),tags$th('r 臨界值'))),
   tags$tbody(lapply(seq_len(nrow(d)),row))))
 })
 survey_raw <- reactive({
  default_file<-if(file.exists('../private/survey.csv'))'../private/survey.csv' else 'data/survey-teaching.csv'
  f <- if(is.null(input$survey_file))default_file else input$survey_file$datapath
  validate(need(file.exists(f),'請選擇調查逐筆 CSV。'))
  d<-read_data(f)
  if('Zname' %in% names(d)){
   fields<-intersect(names(survey_labels),names(d))
   d<-d[fields]
   names(d)<-unname(survey_labels[fields])
  }
  if('遊戲時間' %in% names(d) && !'玩手遊時間' %in% names(d))names(d)[names(d)=='遊戲時間']<-'玩手遊時間'
  d<-d[!tolower(names(d)) %in% c('id','姓名','學號','email','電子郵件')]
  d[]<-lapply(d,function(column)if(is.character(column))trimws(column) else column)
  validate(need(ncol(d)>=2&&!anyDuplicated(names(d)),'CSV 須含至少兩個不同名稱的變數欄。'))
  d
 })
 output$survey_group <- renderUI({
  d<-survey_raw();z<-sort(unique(na.omit(d[['星座']])))
  select('survey_zodiac','選擇星座',c('全體樣本'='',z))
 })
 outputOptions(output,'survey_group',suspendWhenHidden=FALSE)
 survey <- reactive({
  d<-survey_raw()
  if(is.character(d[['自評人格']])){
   original<-unique(na.omit(d[['自評人格']]))
   labels<-sub('^([0-9]+[.] +[^ -~]+) +[A-Za-z].*$', '\\1', original)
   if(!anyDuplicated(labels))d[['自評人格']]<-labels[match(d[['自評人格']],original)]
  }
  observation<-seq_len(nrow(d))
  if(length(input$survey_zodiac)&&nzchar(input$survey_zodiac)){
   take<-which(d[['星座']]==input$survey_zodiac)
   d<-d[take,,drop=FALSE]
   observation<-observation[take]
  }
  attr(d,'observation_numbers')<-observation
  d
 })
 manual <- reactive(checks({
  d<-read.csv(text=input$manual_csv,check.names=FALSE,stringsAsFactors=FALSE)
  if(any(!nzchar(names(d)))||anyDuplicated(names(d))||ncol(d)<2)stop('至少需要兩欄不重複的欄名。')
  d
 }))
 configure <- function(prefix,get_data){
  output[[paste0(prefix,'_options')]] <- renderUI(data_controls(prefix,get_data(),input[[paste0(prefix,'_method')]],
   isolate(input[[paste0(prefix,'_x')]]),isolate(input[[paste0(prefix,'_y')]])))
  output[[paste0(prefix,'_levels')]] <- renderUI({
   method<-input[[paste0(prefix,'_method')]]
   if(!method %in% c('pb','dummy'))return(NULL)
   x<-input[[paste0(prefix,'_x')]];req(length(x)==1)
   d<-get_data();req(x %in% names(d))
   g<-sort(unique(as.character(na.omit(d[[x]]))));g<-g[nzchar(g)]
   row_controls(select(paste0(prefix,'_g0'),if(method=='pb')'第 1 類（0）' else '參照組',g),
    if(method=='pb')select(paste0(prefix,'_g1'),'第 2 類（1）',g,selected=g[2]))
  })
  outputOptions(output,paste0(prefix,'_options'),suspendWhenHidden=FALSE)
  outputOptions(output,paste0(prefix,'_levels'),suspendWhenHidden=FALSE)
  reactive(checks({
   method<-input[[paste0(prefix,'_method')]]
   if(is.null(method))method<-'cor'
   d<-get_data()
   x<-input[[paste0(prefix,'_x')]];y<-input[[paste0(prefix,'_y')]]
   if(is.null(y)){
    defaults<-data_selection(prefix,d,method)
    x<-defaults$x;y<-defaults$y
   }
   validate(need(length(x)&&length(y)&&all(c(x,y) %in% names(d)),
    '請回到分析來源選擇結果變數與至少一個解釋變數。'))
   g<-if(method=='pb')c(input[[paste0(prefix,'_g0')]],input[[paste0(prefix,'_g1')]]) else input[[paste0(prefix,'_g0')]]
   degree<-if(method=='poly')req(input[[paste0(prefix,'_degree')]]) else 2L
   if(prefix=='survey'&&method %in% c('cor','lm')&&'性別' %in% x&&!is.numeric(d[['性別']])){
    gender<-enc2utf8(d[['性別']])
    levels<-sort(unique(gender[!is.na(gender)&nzchar(gender)]),method='radix')
    validate(need(length(levels)==2L,'性別須有兩個有效類別才能納入此分析。'))
    d[['性別']]<-match(gender,levels)-1L
    analysis<-prepare_design(d,method,x,y,g,degree)
    analysis$labels[match('性別',analysis$labels)]<-paste0('性別（1:',levels[2],'）')
    return(analysis)
   }
   prepare_design(d,method,x,y,g,degree)
  }))
 }
 survey_analysis<-configure('survey',survey)
 manual_analysis<-configure('manual',manual)
 register_case<-function(id_prefix){
  get_id<-reactive(req(input[[id_prefix]]))
  output[[paste0(id_prefix,'_source')]]<-renderUI({
   id<-get_id();z<-cases[[id]]
   tagList(p(paste0('來源｜',z$source,' · ',z$sheet)),
    if(id=='ex15b')p('與習題 15.2 的工作簿報表核對。兩個模型都使用同一批 9 筆資料。'))
  })
  output[[paste0(id_prefix,'_options')]]<-renderUI({
   id<-get_id()
   if(id=='ex13')row_controls(
    select('ex13_x','X 變數',head(names(case_data(id)),-1),selected='經驗'),
    select('ex13_kind','方法',methods[1:2]))
   else if(id=='contest')select('contest_model','模型區組',c('區組一 D1、D2'='1','區組二 加入 X1–X4'='2','區組三 加入 X5、X6'='3'),selected='3')
  })
  outputOptions(output,paste0(id_prefix,'_options'),suspendWhenHidden=FALSE)
  output[[paste0(id_prefix,'_csv')]]<-downloadHandler(function()paste0(get_id(),'.csv'),
   function(file)write.csv(case_data(get_id()),file,row.names=FALSE,fileEncoding='UTF-8'))
  reactive(checks({
   id<-get_id();raw<-case_data(id);kind<-cases[[id]]$method
   xs<-head(names(raw),-1);y<-tail(names(raw),1)
   if(id=='contest')xs<-head(xs,c(2,6,8)[as.integer(req(input$contest_model))])
   if(id=='ex13'){xs<-req(input$ex13_x);kind<-req(input$ex13_kind)}
   a<-prepare_design(raw,kind,xs,y,if(kind=='pb')sort(unique(as.character(raw[[xs[1]]])))[1:2] else NULL)
   if(id=='ex15b'||id=='contest'){
    full<-fit_design(a$data)
    base_x<-if(id=='ex15b')c('性別','經驗') else if(length(xs)==8)head(xs,6) else if(length(xs)==6)head(xs,2) else NULL
    if(length(base_x)){
     reduced_design<-prepare_design(raw,'lm',base_x,y)
     reduced<-fit_design(reduced_design$data)
     a$reduced<-reduced_design
     cmp<-anova(reduced,full)
     a$comparison<-p('縮減模型 R² = ',num(summary(reduced)$r.squared),
      '｜ΔR² = ',num(summary(full)$r.squared-summary(reduced)$r.squared),
      '｜F(',cmp$Df[2],', ',df.residual(full),') = ',num(cmp$F[2]),'｜p = ',format.pval(cmp$'Pr(>F)'[2],digits=4))
    }
   }
   a
  }))
 }
 book_analysis<-register_case('case')
 exercise_analysis<-register_case('exercise')
 output$worked_answers<-renderUI({
  id<-req(input$exercise)
  tags$details(open=NA,tags$summary('逐題解答'),exercise_answers(id,case_data(id)))
 })
 analyses<-list(book=book_analysis,exercise=exercise_analysis,survey=survey_analysis,manual=manual_analysis)
 for(key in names(analyses))local({
  id<-key;get_analysis<-analyses[[id]]
  split_results<-id %in% c('book','survey')
  if(id=='survey')output$survey_correlation_matrix<-renderUI(checks(display_correlation_matrix(get_analysis())))
  if(split_results){
   fitted_model<-reactive(fit_design(get_analysis()$data))
   output[[paste0(id,'_coefficients')]]<-renderUI(checks({
    a<-get_analysis()
    if(!a$kind %in% c('cor','pb'))display_result(a,a$comparison,section='details',fit=fitted_model())
   }))
  }
  output[[paste0(id,'_result')]]<-renderUI(checks({
   a<-get_analysis()
   split_model<-split_results&&!a$kind %in% c('cor','pb')
   if(id=='survey'&&split_model)return(display_result(a,section='overview',fit=fitted_model()))
   tagList(if(!is.null(a$reduced))tags$details(tags$summary('查看縮減模型與共線性診斷'),display_result(a$reduced,book=id=='book')),
    if(split_model)display_result(a,section='overview',fit=fitted_model()) else display_result(a,a$comparison,book=id=='book'))
  }))
  diagnostics<-reactive(checks(diagnostic_data(get_analysis())))
  output[[paste0(id,'_diagnostics')]]<-renderUI({
   if(get_analysis()$kind %in% c('cor','pb'))return(NULL)
   d<-diagnostics()
   for(column in c('觀察值','預測值','殘差','標準化殘差','外部學生化殘差'))d[[column]]<-num(d[[column]])
   excel_residual<-d[['Excel 標準化殘差']]
   d[['Excel 標準化殘差']]<-ifelse(is.na(excel_residual),'—',num(excel_residual))
   for(column in c('p','校正後p'))d[[column]]<-ifelse(is.na(d[[column]]),'—',format.pval(d[[column]],digits=4))
   tags$details(tags$summary('逐筆殘差診斷'),
    p('Excel 標準化殘差以全體殘差的樣本標準差為共同分母。標準化殘差以模型的殘差標準誤乘上 √(1 − hᵢᵢ) 為分母，其中 hᵢᵢ 是該筆的槓桿值。'),
    p('逐筆雙尾檢定使用外部學生化殘差。Bonferroni 校正後 p < .05 標為顯著異常。'),
    downloadButton(paste0(id,'_residual_csv'),'下載殘差 CSV'),
    show_table(d))
  })
  output[[paste0(id,'_residual_csv')]]<-downloadHandler(
   function()paste0(id,'-regression-residuals.csv'),
   function(file)write.csv(diagnostics(),file,row.names=FALSE,fileEncoding='UTF-8',na=''))
  selected_option<-function(name)isTRUE(input[[paste0(id,'_',name)]])
  if(id %in% c('survey','manual')){
   output[[paste0(id,'_fitted_control')]]<-renderUI({
    req(input[[paste0(id,'_method')]]=='lm',length(input[[paste0(id,'_x')]])==1)
    checkboxInput(paste0(id,'_fitted'),'橫軸用預測值 Ŷ',value=isolate(selected_option('fitted')))
   })
  }
  output[[paste0(id,'_plot_key')]]<-renderUI(checks(plot_key(get_analysis(),selected_option('fitted'))))
  draw_current_plot<-function()plot_analysis(get_analysis(),selected_option('quadrants'),
   selected_option('zx'),selected_option('zy'),selected_option('mean'),selected_option('fitted'))
  output[[paste0(id,'_plot')]]<-renderPlot(checks(draw_current_plot()))
  hover_model<-reactive({
   a<-get_analysis();d<-a$data;fit<-fit_design(d);x<-plot_x(a,fit,selected_option('fitted'))
   locations<-if(a$kind %in% c('pb','dummy'))x+plot_offsets(x) else x
   list(a=a,x=x,locations=data.frame(x=locations,y=d$y,index=seq_len(nrow(d))),
    residual=residuals(fit),standardized=rstandard(fit))
  })
  output[[paste0(id,'_point_tip')]]<-renderUI({
   hover<-input[[paste0(id,'_hover')]]
   req(hover,hover$coords_css)
   h<-hover_model()
   point<-nearPoints(h$locations,hover,xvar='x',yvar='y',threshold=13,maxpoints=1)
   if(!nrow(point))return(NULL)
   i<-point$index;y<-h$a$data$y
   zx<-selected_option('zx');zy<-selected_option('zy')
   xval<-if(zx)(h$x[i]-mean(h$x))/sd(h$x) else h$x[i]
   yval<-if(zy)(y[i]-mean(y))/sd(y) else y[i]
   e<-if(zy)h$residual[i]/sd(y) else h$residual[i]
   width<-session$clientData[[paste0('output_',id,'_plot_width')]]
   flip<-isTRUE(hover$coords_css$x>(if(is.null(width))600 else width)*.67)
   x_label<-if(fitted_axis(h$a,selected_option('fitted')))if(zx)'z(Ŷ)' else 'Ŷ' else if(zx)'zX' else 'X'
   div(class=paste('point-tip',if(flip)'tip-left'),
    style=sprintf('left:%dpx;top:%dpx',round(hover$coords_css$x),round(hover$coords_css$y)),
    strong(paste('第',h$a$observation[i],'筆')),
    div(paste0(x_label,' = ',chart_num(xval),'，',if(zy)'zY' else 'Y',' = ',chart_num(yval))),
    div(paste0(if(zy)'z 尺度殘差' else '殘差',' = ',chart_num(e))),
    div(paste0('標準化殘差 = ',chart_num(h$standardized[i]))))
  })
  output[[paste0(id,'_plot_label')]]<-renderUI({
   if(selected_option('equation'))checks({
    a<-get_analysis()
    model<-fit_design(a$data)
    div(class='plot-equation-label',tabindex=0,title='拖曳或使用方向鍵移動方程式',
     span(equation_label(a,selected_option('zx')&&!fitted_axis(a,selected_option('fitted')),selected_option('zy'),plot_label=TRUE,model=model)),
     span(paste0('R² = ',chart_num(summary(model)$r.squared))))
   })
  })
  output[[paste0(id,'_equation_text')]]<-renderUI({
   if(selected_option('equation'))checks({
    a<-get_analysis()
    details<-plot_equation(a,selected_option('zx'),selected_option('zy'))
    if(a$kind %in% c('pb','dummy')||(a$kind=='lm'&&ncol(a$data)>2))details
    else span(class='sr-only','迴歸方程式 ',equation_label(a,selected_option('zx'),selected_option('zy')))
   })
  })

 })
 output$raw_survey<-downloadHandler(function()'survey-observations.csv',function(file){
  d<-survey_raw();d<-d[!tolower(names(d)) %in% c('id','姓名','學號','email','電子郵件')]
  write.csv(d,file,row.names=FALSE,fileEncoding='UTF-8',na='')
 })
 current<-reactive(analyses[[req(input$code_scope)]]())
 r_body<-paste(readLines('r-script.txt',encoding='UTF-8'),collapse='\n')
 py_body<-paste(readLines('python.txt',encoding='UTF-8'),collapse='\n')
 script<-reactive({
  a<-current()
  header<-paste(paste0('# ',names(a$labels),' = ',unname(a$labels)),collapse='\n')
  if(input$lang=='R'){
   fit_code<-paste(deparse(fit_design),collapse='\n')
   vif_code<-paste(deparse(vif_table),collapse='\n')
   paste(header,'# 將此檔與 analysis.csv 放在同一個資料夾。',paste0('method <- "',a$kind,'"'),
    paste('fit_design <-',fit_code),paste('vif_table <-',vif_code),r_body,sep='\n')
  }else paste(header,'# python -m pip install numpy scipy',paste0('method = "',a$kind,'"'),py_body,sep='\n')
 })
 output$script_text<-renderUI(checks({
  a<-current()
  filename<-if(req(input$lang)=='R')'analysis.R' else 'analysis.py'
  source_code<-script()
  csv_data<-paste(capture.output(write.csv(a$data,row.names=FALSE)),collapse='\n')
  tagList(
   div(class='toolbar',
    tags$button(type='button',class='btn btn-default',onclick='copyCode(this)','複製語法'),
    file_link('下載語法',filename,source_code,'text/plain'),
    file_link('下載 analysis.csv','analysis.csv',csv_data,'text/csv')),
   p(code(paste(if(input$lang=='R')'Rscript' else 'python',filename))),
   tags$pre(class='source-code',tags$code(source_code)),
   tags$pre(class='console-csv',hidden=NA,csv_data))
 }))
 output$console<-renderUI(checks({
  a<-current()
  if(input$lang=='Python')return(tagList(
   tags$button(type='button',class='btn btn-default',onclick='runPython(this)','執行 Python'),
   tags$pre(class='console',role='status','首次執行會下載 Python 與 SciPy。')))
  env<-new.env()
  env$read.csv<-function(file,...)a$data
  connection<-textConnection(script())
  on.exit(close(connection))
  tags$pre(class='console',paste(capture.output(source(connection,local=env,echo=TRUE,print.eval=TRUE,max.deparse.length=Inf)),collapse='\n'))
 }))
}
shinyApp(ui,server)


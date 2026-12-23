(function(root){'use strict';
function positive(v){if(typeof v!=='number'||!Number.isFinite(v)||v<=0)throw Error('Informe valores positivos e válidos.');return v;}
function pace(km,seconds){return positive(seconds)/positive(km)}
function speed(km,seconds){return 3600/pace(km,seconds)}
function race(km,secondsPerKm){return positive(km)*positive(secondsPerKm)}
function weekly(goal,approved,days){positive(goal);if(!Number.isFinite(approved)||approved<0||!Number.isInteger(days)||days<0)throw Error('Valores inválidos.');return days?Math.max(0,goal-approved)*7/days:null;}
function hydration(kg){if(!Number.isFinite(kg)||kg<30||kg>250)throw Error('Informe um peso entre 30 e 250 kg.');return {min:Math.round(kg*30),max:Math.round(kg*35)};}
function duration(s){if(!Number.isFinite(s)||s<0)throw Error('Tempo inválido.');s=Math.round(s);return `${Math.floor(s/3600)}:${String(Math.floor(s%3600/60)).padStart(2,'0')}:${String(s%60).padStart(2,'0')}`;}
const api={pace,speed,race,weekly,hydration,duration};if(typeof module!=='undefined')module.exports=api;else root.CPVTools=api;
})(globalThis);
